import '../models/app_settings.dart';
import '../models/reminder_item.dart';
import '../models/work_task.dart';
import '../models/zalo_message.dart';
import 'local_search_service.dart';

class FollowUpCommitment {
  const FollowUpCommitment({
    required this.targetName,
    required this.title,
    required this.description,
    required this.deadlineLabel,
    required this.scheduledAt,
    required this.spokenMessage,
    required this.promiseSnippet,
  });

  final String targetName;
  final String title;
  final String description;
  final String deadlineLabel;
  final DateTime scheduledAt;
  final String spokenMessage;
  final String promiseSnippet;
}

/// Vòng lặp tự giữ lời hứa (Follow-up Loop):
/// 1) Tự nhận diện lời hứa / cam kết xử lý sau trong câu trả lời của AI hoặc của chính bạn
///    (VD: "lát em gửi file", "chiều em báo lại", "để em kiểm tra rồi nhắn lại", "mai em nộp").
/// 2) Tự tính mốc nhắc hợp lý theo cụm thời gian tiếng Việt và sinh đầu việc + lịch hẹn nhắc bạn.
/// 3) Tự phát hiện khi bạn đã thực sự gửi file hoặc nhắn lại hoàn tất cho người đó để tự đóng việc & hủy báo thức.
class FollowUpLoopService {
  static final RegExp _alreadyDoneRegex = RegExp(
    r'\b(da gui|vua gui|gui roi|da bao|bao roi|da nop|nop roi|da xong|xong roi|hoan thanh roi|khong co gi|cam on|chuc ngu ngon|nghe day)\b',
    caseSensitive: false,
  );

  static final RegExp _promiseRegex = RegExp(
    r'('
    r'(lat|ti|ty|chut|choc)(\s+nua)?\s+(em|minh|anh|toi|thay|chau)?\s*(se\s+)?(gui|bao|nhan|xem|kiem tra|tra loi|goi|nop|lam|chuyen|cap nhat|phan hoi)'
    r'|se\s+(gui|bao|nhan|xem|kiem tra|xu ly|tra loi|goi|hoan thien|nop|chuyen|cap nhat|phan hoi)'
    r'|de\s+(em|minh|anh|toi|thay|chau)\s+(xem|kiem tra|hoi|tim|gui|bao|lam|xu ly|tong hop)'
    r'|roi\s+(em|minh|anh|toi|thay|chau)?\s*(se\s+)?(bao|nhan|gui|tra loi|goi)\s+lai'
    r'|(trua nay|chieu nay|toi nay|sang mai|chieu mai|ngay mai|mai|tuan sau|cuoi ngay)\s+(em|minh|anh|toi|thay|chau)?\s*(se\s+)?(gui|bao|nhan|nop|lam|xem|tra loi|goi|chuyen)'
    r'|(xong viec|ve den|ranh|khi nao xong)\s+(em|minh|anh|toi|thay|chau)?\s*(se\s+)?(gui|bao|nhan|goi|tra loi)'
    r'|(gui lai|bao lai|nhan lai|phan hoi lai|tra loi lai)\s+(sau|som|nhe|nha|a)'
    r')',
    caseSensitive: false,
  );

  static final RegExp _fulfillmentRegex = RegExp(
    r'\b(gui (anh|chi|thay|co|em|ban|phu huynh|nhom|moi nguoi|lai)|day a|em gui|minh gui|anh gui|thay gui|da gui|vua gui|gui roi|da nop|da xong|xong roi|ket qua la|em bao lai|em kiem tra roi|da kiem tra|da xu ly)\b',
    caseSensitive: false,
  );

  static String _norm(String raw) {
    return LocalSearchService.normalizeVi(raw)
        .replaceAll(RegExp(r'[^a-z0-9\s:/]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Phân tích 1 câu trả lời đã gửi (từ AI hoặc từ chính người dùng) xem có lời hứa cần giữ không.
  static FollowUpCommitment? extractCommitmentFromReply({
    required String targetName,
    required String replyText,
    String triggerSummary = '',
    DateTime? now,
  }) {
    final cleanReply = replyText.trim();
    if (cleanReply.length < 8) return null;
    final norm = _norm(cleanReply);
    if (norm.isEmpty) return null;

    if (!_promiseRegex.hasMatch(norm)) return null;
    // Nếu chỉ nói ngắn gọn kiểu "đã gửi rồi" mà không kèm lời hứa làm thêm gì khác -> bỏ qua
    if (_alreadyDoneRegex.hasMatch(norm) &&
        !norm.contains('se ') &&
        !norm.contains('lat') &&
        !norm.contains('chieu') &&
        !norm.contains('mai') &&
        !norm.contains('bao lai') &&
        !norm.contains('gui lai')) {
      return null;
    }

    final current = now ?? DateTime.now();
    final scheduledAt = _resolveFollowUpTime(norm, current);
    final hh = scheduledAt.hour.toString().padLeft(2, '0');
    final mm = scheduledAt.minute.toString().padLeft(2, '0');
    final isToday = scheduledAt.year == current.year &&
        scheduledAt.month == current.month &&
        scheduledAt.day == current.day;
    final deadlineLabel = isToday
        ? '$hh:$mm hôm nay'
        : '$hh:$mm ngày ${scheduledAt.day.toString().padLeft(2, '0')}/${scheduledAt.month.toString().padLeft(2, '0')}';

    final actionHint = _inferShortActionLabel(norm);
    final title = '[Giữ lời hứa] $actionHint cho $targetName';
    final snippet = cleanReply.length > 140
        ? '${cleanReply.substring(0, 140)}...'
        : cleanReply;

    final descBuf = StringBuffer()
      ..writeln('Đã hẹn trả lời "$targetName": "$snippet"');
    if (triggerSummary.trim().isNotEmpty) {
      descBuf.writeln('Tin nhắn gốc: ${triggerSummary.trim()}');
    }
    descBuf.write('Hạn tự nhắc: $deadlineLabel (tự đóng khi bạn gửi xong).');

    final spoken =
        'Nhắc giữ lời hứa với $targetName: bạn đã hẹn $actionHint lúc $hh giờ $mm phút.';

    return FollowUpCommitment(
      targetName: targetName,
      title: title,
      description: descBuf.toString().trim(),
      deadlineLabel: deadlineLabel,
      scheduledAt: scheduledAt,
      spokenMessage: spoken,
      promiseSnippet: snippet,
    );
  }

  static String _inferShortActionLabel(String norm) {
    if (norm.contains('file') ||
        norm.contains('tai lieu') ||
        norm.contains('bao cao') ||
        norm.contains('anh') ||
        norm.contains('gui')) {
      return 'Gửi thông tin/tài liệu';
    }
    if (norm.contains('kiem tra') || norm.contains('xem')) {
      return 'Kiểm tra và báo lại';
    }
    if (norm.contains('nop') || norm.contains('hoan thien')) {
      return 'Hoàn thiện và nộp';
    }
    if (norm.contains('goi')) {
      return 'Gọi lại trao đổi';
    }
    if (norm.contains('chuyen')) {
      return 'Chuyển thông tin/xử lý';
    }
    return 'Nhắn phản hồi lại';
  }

  static DateTime _resolveFollowUpTime(String norm, DateTime now) {
    // 1. Giờ cụ thể trong câu: "11h30", "14 giờ", "9h"
    final explicitHour = RegExp(r'\b(\d{1,2})\s*(?:h|gio)\s*(\d{1,2})?\b').firstMatch(norm);
    if (explicitHour != null) {
      var h = int.tryParse(explicitHour.group(1) ?? '') ?? -1;
      final m = int.tryParse(explicitHour.group(2) ?? '0') ?? 0;
      if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
        if ((norm.contains('chieu') || norm.contains('toi')) && h >= 1 && h <= 11) {
          h += 12;
        }
        var dt = DateTime(now.year, now.month, now.day, h, m);
        if (norm.contains('mai') || dt.isBefore(now.add(const Duration(minutes: 5)))) {
          dt = dt.add(const Duration(days: 1));
        }
        return dt;
      }
    }

    // 2. Các mốc tương đối trong tiếng Việt
    if (norm.contains('sang mai')) {
      final tmr = now.add(const Duration(days: 1));
      return DateTime(tmr.year, tmr.month, tmr.day, 8, 0);
    }
    if (norm.contains('chieu mai')) {
      final tmr = now.add(const Duration(days: 1));
      return DateTime(tmr.year, tmr.month, tmr.day, 14, 0);
    }
    if (norm.contains('ngay mai') || RegExp(r'\bmai\b').hasMatch(norm)) {
      final tmr = now.add(const Duration(days: 1));
      return DateTime(tmr.year, tmr.month, tmr.day, 8, 30);
    }
    if (norm.contains('tuan sau')) {
      final nextW = now.add(const Duration(days: 7));
      return DateTime(nextW.year, nextW.month, nextW.day, 8, 30);
    }
    if (norm.contains('trua nay')) {
      final noon = DateTime(now.year, now.month, now.day, 12, 0);
      return noon.isAfter(now.add(const Duration(minutes: 15)))
          ? noon
          : now.add(const Duration(minutes: 45));
    }
    if (norm.contains('chieu nay')) {
      final aft = DateTime(now.year, now.month, now.day, 14, 30);
      if (aft.isAfter(now.add(const Duration(minutes: 15)))) return aft;
      final lateAft = now.add(const Duration(minutes: 60));
      return lateAft.hour >= 18
          ? DateTime(now.year, now.month, now.day, 17, 30)
          : lateAft;
    }
    if (norm.contains('toi nay') || norm.contains('cuoi ngay')) {
      final eve = DateTime(now.year, now.month, now.day, 19, 30);
      return eve.isAfter(now.add(const Duration(minutes: 15)))
          ? eve
          : now.add(const Duration(minutes: 45));
    }
    if (norm.contains('lat') ||
        norm.contains('ti nua') ||
        norm.contains('ty nua') ||
        norm.contains('chut nua') ||
        norm.contains('choc nua') ||
        norm.contains('ngay')) {
      return now.add(const Duration(minutes: 30));
    }

    // 3. Mặc định: nhắc sau 60 phút (nếu quá 21h tối thì dời sang 08:00 sáng hôm sau)
    final def = now.add(const Duration(minutes: 60));
    if (def.hour >= 21 || def.hour < 6) {
      final tmr = def.hour >= 21 ? now.add(const Duration(days: 1)) : now;
      return DateTime(tmr.year, tmr.month, tmr.day, 8, 0);
    }
    return def;
  }

  /// Kiểm tra 1 tin nhắn MỚI do chính bạn gửi ra (`isSelf`) có hoàn tất lời hứa đang mở không.
  static bool isFulfillmentMessage(ZaloMessage selfMsg, WorkTask openFollowUpTask) {
    if (!selfMsg.isSelf) return false;
    if (!openFollowUpTask.title.startsWith('[Giữ lời hứa]')) return false;
    // Nếu bạn gửi kèm tệp/ảnh mới cho đúng đối tượng đó -> coi như đã gửi tài liệu hoàn tất!
    if (selfMsg.attachments.isNotEmpty) return true;

    final norm = _norm(selfMsg.text);
    if (norm.length < 4) return false;
    // Nếu tin mới lại là một lời hứa trì hoãn khác -> KHÔNG coi là hoàn tất
    if (_promiseRegex.hasMatch(norm) && !_alreadyDoneRegex.hasMatch(norm)) {
      return false;
    }
    if (_fulfillmentRegex.hasMatch(norm)) return true;
    // Nếu tin trả lời thực chất dài (>= 25 ký tự) cho đúng người đang đợi phản hồi -> coi như đã phản hồi xong
    return norm.length >= 25;
  }

  static WorkTask toWorkTask(FollowUpCommitment c, {DateTime? now}) {
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return WorkTask(
      id: 'followup_task_${ts}_${c.targetName.hashCode.abs() % 9999}',
      title: c.title,
      description: c.description,
      sourceTarget: c.targetName,
      assignee: 'Tôi',
      deadline: c.deadlineLabel,
      priority: TaskPriority.high,
      category: TaskCategory.submission,
      status: TaskStatus.todo,
      createdAt: now ?? DateTime.now(),
    );
  }

  static ReminderItem toReminderItem(FollowUpCommitment c, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final ts = current.millisecondsSinceEpoch;
    final notifId = (ts % 100000000) + (c.targetName.hashCode.abs() % 997);
    return ReminderItem(
      id: 'followup_rem_${ts}_${c.targetName.hashCode.abs() % 9999}',
      notificationId: notifId,
      title: c.title,
      description: c.description,
      sourceTarget: c.targetName,
      sender: 'Giữ lời hứa',
      scheduledAt: c.scheduledAt,
      leadMinutes: 0,
      alertMode: ReminderAlertMode.alarmFullScreenVoice,
      repeat: ReminderRepeat.once,
      spokenMessage: c.spokenMessage,
      isUrgent: false,
      enabled: true,
      status: ReminderStatus.active,
      isAutoExtracted: true,
      createdAt: current,
    );
  }
}
