import 'package:flutter/material.dart';

import '../models/zalo_message.dart';
import '../state/app_controller.dart';
import '../theme/app_theme.dart';

/// Tab thử nghiệm "Zalo App" (Native):
/// - Không cần Zalo Web / WebView
/// - Kết hợp Thông báo Zalo + Trợ năng (Accessibility) + Tệp gốc trong /Download/Zalo/
class ZaloNativeScreen extends StatefulWidget {
  final AppController controller;

  const ZaloNativeScreen({super.key, required this.controller});

  @override
  State<ZaloNativeScreen> createState() => _ZaloNativeScreenState();
}

class _ZaloNativeScreenState extends State<ZaloNativeScreen> {
  int _subTab = 0; // 0 = Hội thoại, 1 = Tệp trên máy
  String? _selectedTarget;
  String _searchQuery = '';
  String _fileFilter = 'all'; // all, document, media
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _replyCtrl = TextEditingController();
  bool _sendingReply = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.refreshAccessibilityStatus();
      if (widget.controller.localZaloFiles.isEmpty) {
        widget.controller.scanLocalZaloFiles();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _replyCtrl.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '$hh:$mm';
    }
    final dd = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$dd/$mo $hh:$mm';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _handleSendQuickReply(String targetName) async {
    final text = _replyCtrl.text.trim();
    if (text.isEmpty || _sendingReply) return;
    setState(() => _sendingReply = true);
    final ok = await widget.controller.sendNativeQuickReply(targetName, text);
    if (!mounted) return;
    setState(() => _sendingReply = false);
    if (ok) {
      _replyCtrl.clear();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Chưa có phiên trả lời nhanh từ thông báo Zalo cho cuộc trò chuyện này.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _handleAttachmentTap(
    BuildContext context,
    AppController c, {
    required String targetName,
    required String fileName,
    required String localPath,
  }) async {
    var path = localPath;
    if (path.isEmpty) {
      await c.scanLocalZaloFiles();
      path = c.findLocalZaloFilePath(fileName);
    }
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  path.isNotEmpty
                      ? 'Đã tìm thấy tệp gốc trên máy.'
                      : 'Tệp này chưa có trong /Download/Zalo/. Hãy mở app Zalo và chạm tải tệp 1 lần.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: path.isNotEmpty
                        ? Colors.green.shade700
                        : AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                if (path.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            Navigator.of(sheetCtx).pop();
                            final ok = await c.openLocalFile(path);
                            if (!ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Không tìm thấy ứng dụng phù hợp để mở tệp này.'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.open_in_new_rounded, size: 17),
                          label: const Text('Mở tệp'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: c.isAnalyzing
                              ? null
                              : () async {
                                  Navigator.of(sheetCtx).pop();
                                  await c.analyzeLocalZaloFile(
                                    {'name': fileName, 'path': path},
                                    targetName: targetName,
                                  );
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Đã gửi AI phân tích "$fileName".'),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                          label: const Text('Phân tích AI'),
                        ),
                      ),
                    ],
                  ),
                ] else ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        Navigator.of(sheetCtx).pop();
                        await c.openZaloAppNative();
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: const Text('Mở app Zalo để tải tệp'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;

        // Nếu đang mở chi tiết 1 cuộc trò chuyện: chặn vuốt/bấm Back hệ thống để quay về danh sách hội thoại thay vì thoát app
        if (_selectedTarget != null) {
          return PopScope(
            canPop: c.currentTabIndex != 1,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _selectedTarget != null && c.currentTabIndex == 1) {
                setState(() => _selectedTarget = null);
              }
            },
            child: _buildChatDetail(context, c, _selectedTarget!),
          );
        }

        // Nhóm tin nhắn theo targetName
        final grouped = <String, List<ZaloMessage>>{};
        for (final m in c.messages) {
          final key = m.targetName.trim();
          if (key.isEmpty) continue;
          grouped.putIfAbsent(key, () => <ZaloMessage>[]).add(m);
        }
        final convEntries = grouped.entries.toList()
          ..sort((a, b) {
            final ta = a.value.last.capturedAt;
            final tb = b.value.last.capturedAt;
            return tb.compareTo(ta);
          });

        final q = _searchQuery.trim().toLowerCase();
        final filteredConvs = q.isEmpty
            ? convEntries
            : convEntries.where((e) {
                if (e.key.toLowerCase().contains(q)) return true;
                return e.value.any(
                  (m) =>
                      m.text.toLowerCase().contains(q) ||
                      m.sender.toLowerCase().contains(q),
                );
              }).toList();

        final filteredFiles = c.localZaloFiles.where((f) {
          final cat = (f['category'] ?? 'document').toString();
          if (_fileFilter == 'document' && cat != 'document') return false;
          if (_fileFilter == 'media' && cat != 'image' && cat != 'video') {
            return false;
          }
          if (q.isNotEmpty) {
            final name = (f['name'] ?? '').toString().toLowerCase();
            if (!name.contains(q)) return false;
          }
          return true;
        }).toList();

        return Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            backgroundColor: AppTheme.surface,
            elevation: 0,
            titleSpacing: 12,
            title: Row(
              children: [
                Icon(
                  Icons.phone_android_rounded,
                  color: AppTheme.primaryAdaptive,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Zalo App',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Thử nghiệm',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryAdaptive,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Mở app Zalo điện thoại',
                onPressed: () async {
                  final ok = await c.openZaloAppNative();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Không tìm thấy ứng dụng Zalo trên máy.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Chuẩn hóa giờ, dọn rác & sắp xếp lại toàn bộ tin đã lưu',
                onPressed: () async {
                  await c.scanLocalZaloFiles();
                  final res = await c.sanitizeAndResortSavedMessages();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Đã chuẩn hóa: dọn ${res.removed} tin rác/trùng, sửa giờ & tên ${res.fixed} tin.',
                        ),
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.auto_fix_high_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Làm mới trạng thái & tệp máy',
                onPressed: () async {
                  await c.refreshAccessibilityStatus();
                  await c.scanLocalZaloFiles();
                },
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildStatusCard(context, c),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildSegmentBtn(
                        label: 'Hội thoại (${convEntries.length})',
                        icon: Icons.forum_outlined,
                        active: _subTab == 0,
                        onTap: () => setState(() => _subTab = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildSegmentBtn(
                        label: 'Tệp máy (${c.localZaloFiles.length})',
                        icon: Icons.folder_open_rounded,
                        active: _subTab == 1,
                        onTap: () {
                          setState(() => _subTab = 1);
                          if (c.localZaloFiles.isEmpty) {
                            c.scanLocalZaloFiles();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    hintText: _subTab == 0
                        ? 'Tìm nhóm, người gửi hoặc nội dung tin...'
                        : 'Tìm tệp trong /Download/Zalo/...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: AppTheme.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppTheme.border),
                    ),
                  ),
                ),
              ),
              if (_subTab == 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  child: Row(
                    children: [
                      _buildFilterChip('Tất cả', 'all'),
                      const SizedBox(width: 6),
                      _buildFilterChip('Tài liệu', 'document'),
                      const SizedBox(width: 6),
                      _buildFilterChip('Ảnh & Video', 'media'),
                    ],
                  ),
                ),
              Expanded(
                child: _subTab == 0
                    ? _buildConversationList(filteredConvs)
                    : _buildLocalFilesList(context, c, filteredFiles),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStatusCard(BuildContext context, AppController c) {
    final a11yOk = c.isAccessibilityEnabled;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 2),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                a11yOk
                    ? Icons.check_circle_rounded
                    : Icons.accessibility_new_rounded,
                color: a11yOk ? Colors.green : Colors.orange,
                size: 18,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  a11yOk
                      ? 'Trợ năng đang bật${c.accessibilityCapturedCount > 0 ? ' • Đã gom ${c.accessibilityCapturedCount} tin' : ''}'
                      : 'Bật Trợ năng để gom lịch sử cũ trực tiếp từ app Zalo',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!a11yOk)
                TextButton(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => c.openAccessibilitySettings(),
                  child: const Text(
                    'Bật ngay',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                )
              else
                SizedBox(
                  height: 26,
                  child: Switch(
                    value: c.accessibilityCaptureEnabled,
                    onChanged: (v) => c.setAccessibilityCaptureEnabled(v),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
          if (a11yOk && !c.isAccessibilityRunning)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Dịch vụ Trợ năng đang bị hệ thống tạm dừng sau khi cập nhật — vào Cài đặt Trợ năng tắt rồi bật lại.',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.orange.shade700,
                ),
              ),
            )
          else if (c.accessibilityDebugInfo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                c.accessibilityDebugInfo,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else if (c.accessibilityLastConversation.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Đoạn chat vừa đọc trên Zalo: ${c.accessibilityLastConversation}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSegmentBtn({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: active ? AppTheme.primarySoft : AppTheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? AppTheme.primaryAdaptive : AppTheme.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color:
                  active ? AppTheme.primaryAdaptive : AppTheme.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active
                      ? AppTheme.primaryAdaptive
                      : AppTheme.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final selected = _fileFilter == value;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _fileFilter = value),
    );
  }

  Widget _buildConversationList(
      List<MapEntry<String, List<ZaloMessage>>> entries) {
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 40,
                color: AppTheme.textSecondary,
              ),
              SizedBox(height: 10),
              Text(
                'Chưa có hội thoại nào được gom.\nBật Trợ năng rồi mở app Zalo lướt xem nhóm để app tự lưu vào đây.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
      itemCount: entries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final name = entry.key;
        final msgs = entry.value;
        final last = msgs.last;
        final fileCount =
            msgs.fold<int>(0, (sum, m) => sum + m.attachments.length);
        final initials = name.isNotEmpty ? name.characters.first.toUpperCase() : 'Z';

        return Material(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _selectedTarget = name),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppTheme.primarySoft,
                    child: Text(
                      initials,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryAdaptive,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _formatTime(last.capturedAt),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${last.isSelf ? "Bạn" : last.sender}: ${last.text.isNotEmpty ? last.text : "[Tệp đính kèm]"}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.primarySoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                fileCount > 0
                                    ? '${msgs.length} tin • $fileCount tệp'
                                    : '${msgs.length} tin',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.primaryAdaptive,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLocalFilesList(
    BuildContext context,
    AppController c,
    List<Map<String, dynamic>> files,
  ) {
    if (c.isScanningLocalZaloFiles) {
      return const Center(child: CircularProgressIndicator());
    }
    if (files.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.folder_off_outlined,
                size: 40,
                color: AppTheme.textSecondary,
              ),
              const SizedBox(height: 10),
              Text(
                'Chưa tìm thấy tệp nào trong /Download/Zalo/ hoặc /Pictures/Zalo/.\nHãy đảm bảo đã cấp quyền truy cập tệp và tải tệp trên app Zalo.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => c.scanLocalZaloFiles(),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Quét lại thư mục Zalo'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 16),
      itemCount: files.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final f = files[index];
        final name = (f['name'] ?? '').toString();
        final cat = (f['category'] ?? 'document').toString();
        final size = (f['size'] as int?) ?? 0;
        final modMs = (f['modifiedMs'] as int?) ?? 0;
        final folder = (f['folder'] ?? 'Zalo').toString();
        final dt = modMs > 0
            ? DateTime.fromMillisecondsSinceEpoch(modMs)
            : DateTime.now();

        IconData icon = Icons.description_outlined;
        Color iconColor = Colors.blue;
        if (cat == 'image') {
          icon = Icons.image_outlined;
          iconColor = Colors.green;
        } else if (cat == 'video') {
          icon = Icons.videocam_outlined;
          iconColor = Colors.purple;
        } else if (name.toLowerCase().endsWith('.pdf')) {
          icon = Icons.picture_as_pdf_outlined;
          iconColor = Colors.redAccent;
        }

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatSize(size)} • ${_formatTime(dt)} • $folder',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (cat == 'document' || cat == 'image')
                TextButton(
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                  ),
                  onPressed: c.isAnalyzing
                      ? null
                      : () async {
                          await c.analyzeLocalZaloFile(f);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Đã gửi AI phân tích "$name".'),
                                duration: const Duration(seconds: 3),
                              ),
                            );
                          }
                        },
                  child: const Text(
                    'Phân tích',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildChatDetail(
    BuildContext context,
    AppController c,
    String targetName,
  ) {
    DateTime effectiveTime(ZaloMessage m) {
      final tl = m.timeLabel.trim();
      final fullMatch =
          RegExp(r'^(\d{1,2}):(\d{2})\s+(\d{1,2})/(\d{1,2})/(\d{4})')
              .firstMatch(tl);
      if (fullMatch != null) {
        final hh = int.tryParse(fullMatch.group(1)!) ?? 0;
        final mm = int.tryParse(fullMatch.group(2)!) ?? 0;
        final dd = int.tryParse(fullMatch.group(3)!) ?? 1;
        final mo = int.tryParse(fullMatch.group(4)!) ?? 1;
        final yy = int.tryParse(fullMatch.group(5)!) ?? m.capturedAt.year;
        return DateTime(yy, mo, dd, hh, mm, m.capturedAt.second, m.capturedAt.millisecond);
      }
      final hmMatch = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(tl);
      if (hmMatch != null) {
        final hh = int.tryParse(hmMatch.group(1)!) ?? m.capturedAt.hour;
        final mm = int.tryParse(hmMatch.group(2)!) ?? m.capturedAt.minute;
        return DateTime(
          m.capturedAt.year,
          m.capturedAt.month,
          m.capturedAt.day,
          hh,
          mm,
          m.capturedAt.second,
          m.capturedAt.millisecond,
        );
      }
      return m.capturedAt;
    }

    final rawThread = c.messages
        .where(
          (m) =>
              m.targetName.trim().toLowerCase() ==
              targetName.trim().toLowerCase(),
        )
        .toList()
      ..sort((a, b) => effectiveTime(a).compareTo(effectiveTime(b)));

    // Loại bỏ bản ghi trùng nội dung giữa Zalo Web và Zalo App trong cùng hội thoại
    final threadMsgs = <ZaloMessage>[];
    final seenInThread = <String>{};
    for (final m in rawThread) {
      final normTxt = m.text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final key = '${m.isSelf ? "1" : "0"}|$normTxt|${m.timeLabel.trim()}';
      if (seenInThread.add(key)) {
        threadMsgs.add(m);
      }
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => setState(() => _selectedTarget = null),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              targetName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Text(
              '${threadMsgs.length} tin nhắn đã lưu cục bộ',
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Xóa cache hội thoại này để gom lại sạch',
            onPressed: () async {
              await c.clearLocalThreadMessages(targetName);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Đã dọn cache "$targetName" — mở Zalo lướt lại để gom chuẩn thời gian.'),
                    duration: const Duration(seconds: 3),
                  ),
                );
              }
            },
            icon: const Icon(Icons.cleaning_services_outlined, size: 19),
          ),
          IconButton(
            tooltip: 'Mở app Zalo để cuộn lấy thêm tin cũ',
            onPressed: () => c.openZaloAppNative(),
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: threadMsgs.isEmpty
                ? Center(
                    child: Text(
                      'Chưa có tin nhắn nào trong hội thoại này.',
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    itemCount: threadMsgs.length,
                    itemBuilder: (context, idx) {
                      final m = threadMsgs[threadMsgs.length - 1 - idx];
                      final isSelf = m.isSelf;
                      return Align(
                        alignment: isSelf
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: isSelf
                                ? AppTheme.primarySoft
                                : AppTheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelf
                                  ? AppTheme.primaryAdaptive.withAlpha(76)
                                  : AppTheme.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isSelf && m.sender.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    m.sender,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.primaryAdaptive,
                                    ),
                                  ),
                                ),
                              if (m.text.isNotEmpty)
                                SelectableText(
                                  m.text,
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              if (m.attachments.isNotEmpty)
                                ...m.attachments.map((att) {
                                  final cleanName = att.name
                                      .replaceAll(
                                        RegExp(r'^\[File\]\s*', caseSensitive: false),
                                        '',
                                      )
                                      .trim();
                                  final resolvedPath = att.localPath.isNotEmpty
                                      ? att.localPath
                                      : c.findLocalZaloFilePath(cleanName);
                                  final hasLocal = resolvedPath.isNotEmpty;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => _handleAttachmentTap(
                                        context,
                                        c,
                                        targetName: targetName,
                                        fileName: cleanName.isNotEmpty
                                            ? cleanName
                                            : att.name,
                                        localPath: resolvedPath,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.background,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(
                                            color: hasLocal
                                                ? Colors.green.withAlpha(120)
                                                : AppTheme.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              hasLocal
                                                  ? Icons.check_circle_outline
                                                  : Icons.attach_file_rounded,
                                              size: 15,
                                              color: hasLocal
                                                  ? Colors.green
                                                  : AppTheme.primaryAdaptive,
                                            ),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                hasLocal
                                                    ? '$cleanName (Mở tệp)'
                                                    : cleanName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 15,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              const SizedBox(height: 3),
                              Text(
                                m.timeLabel.isNotEmpty
                                    ? m.timeLabel
                                    : _formatTime(m.capturedAt),
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _replyCtrl,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      hintText: 'Trả lời nhanh qua thông báo Zalo (không cần Web)...',
                      filled: true,
                      fillColor: AppTheme.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: AppTheme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: AppTheme.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sendingReply
                      ? null
                      : () => _handleSendQuickReply(targetName),
                  icon: _sendingReply
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_rounded, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
