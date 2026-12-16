import '../models/monitored_target.dart';
import '../models/zalo_message.dart';
import 'local_search_service.dart';

enum LocalQuickReplyAction {
  /// Không đủ điều kiện xử lý cục bộ -> bắt buộc chuyển lên AI API thật.
  escalateToAi,

  /// Tin chỉ là lời kết / thả cảm xúc / xã giao không cần đáp lại -> im lặng, 0 API.
  silentSkip,

  /// Trả lời ngay cục bộ (0-token) bằng câu hợp ngữ cảnh và phong cách giao tiếp.
  replyLocally,
}

class LocalQuickReplyDecision {
  const LocalQuickReplyDecision({
    required this.action,
    this.replyText = '',
    this.reason = '',
    this.intent = '',
  });

  final LocalQuickReplyAction action;
  final String replyText;
  final String reason;
  final String intent;

  bool get shouldReplyLocally =>
      action == LocalQuickReplyAction.replyLocally && replyText.trim().isNotEmpty;
  bool get shouldSkipSilently => action == LocalQuickReplyAction.silentSkip;
  bool get shouldEscalateToAi => action == LocalQuickReplyAction.escalateToAi;
}

class _PersonaStyle {
  const _PersonaStyle({
    required this.selfPronoun,
    required this.otherPronoun,
    required this.formal,
    required this.intimate,
    required this.isTeacherToStudent,
    required this.isTeacherToParent,
  });

  final String selfPronoun;
  final String otherPronoun;
  final bool formal;
  final bool intimate;
  final bool isTeacherToStudent;
  final bool isTeacherToParent;
}

/// Cơ chế phản hồi nhanh nội bộ 0-token chuyên xử lý các tin gọi ngắn / xã giao độc lập
/// (như "ê.", "alo", "ơi", "chào...", "cảm ơn", "ngủ ngon", "ok", "👍")
/// theo đúng vai trò, xưng hô và phong cách giao tiếp của từng người/nhóm.
///
/// Bảo vệ chặt ngữ cảnh:
/// - KHÔNG bao giờ chặn tin có tệp đính kèm, dấu hỏi nội dung, số liệu/ngày giờ, từ khóa công việc.
/// - KHÔNG bao giờ chặn tin ngắn nằm trong chuỗi nhiều tin nhắn có nghĩa cùng đợt gửi (batch).
/// - KHÔNG bao giờ chặn tin ngắn nếu trong 3 phút gần nhất đối phương vừa gửi tin có nội dung thực sự
///   (tránh hiểu nhầm tin giục "ê." / "alo" sau một câu hỏi thật).
class LocalQuickReplyService {
  static final Map<String, DateTime> _lastLocalReplyAt = {};

  /// Thời gian gom đệm gợi ý: nếu tin mới là tiếng gọi ngắn ("ê", "alo", "ơi"),
  /// chờ lâu hơn một chút (3.8s) để nếu đối phương đang gõ tiếp câu hỏi thật thì gom chung 1 đợt.
  static bool isPotentialBurstStarter(String text) {
    final norm = _normalize(text);
    if (norm.isEmpty || norm.length > 16) return false;
    return _calloutRegex.hasMatch(norm);
  }

  static final RegExp _workOrMeaningfulRegex = RegExp(
    r'(truong|thcs|lich|hop|thi dua|bao cao|cong van|ke hoach|nghi|day|lop|hoc sinh|to |chuyen mon|giao vien|\bgv\b|bgh|hieu truong|nop|han|may gio|khi nao|o dau|bao nhieu|chuyen tien|stk|tai khoan|gui file|tai lieu|diem|thi|kiem tra|phu huynh|cong doan|chi bo|don|giay|so |ngay |thang |nam |tuan |mai |hom nay|chieu nay|sang mai|toi nay|thu [2-7]|chu nhat|\d{1,2}[:h]\d{0,2}|\d{1,2}/\d{1,2})',
    caseSensitive: false,
  );

  static final RegExp _calloutRegex = RegExp(
    r'^(e+|eh+|ey+|nay|alo+|a lo+|oi+|oii+|ban oi|anh oi|chi oi|em oi|thay oi|co oi|tu oi|thay tu oi|anh tu oi|em tu oi|bac oi|chu oi|sep oi|co day khong|co o day khong|rảnh khong|ranh khong|ranh ko|co ranh ko|ban khong|ban ko|ngu chua|day chua)$',
    caseSensitive: false,
  );

  static final RegExp _greetingRegex = RegExp(
    r'^(chao|chao buoi sang|chao buoi trua|chao buoi chieu|chao buoi toi|chao ngay moi|hello|hi|hey|chao anh|chao chi|chao em|chao thay|chao co|chao ban|em chao anh|em chao chi|em chao thay|em chao co|con chao|chau chao|good morning|morning)$',
    caseSensitive: false,
  );

  static final RegExp _thanksRegex = RegExp(
    r'^(cam on|cam on nhieu|cam on nhe|cam on nha|cam on anh|cam on chi|cam on em|cam on thay|cam on co|cam on ban|em cam on|em cam on anh|em cam on chi|em cam on thay|em cam on co|minh cam on|thanks|thank you|thank|tks|tkss|da cam on)$',
    caseSensitive: false,
  );

  static final RegExp _goodnightRegex = RegExp(
    r'^(ngu ngon|chuc ngu ngon|ngu ngon nhe|ngu ngon nha|ngu som di|g9|good night|chuc anh ngu ngon|chuc chi ngu ngon|chuc em ngu ngon|chuc thay ngu ngon|chuc ban ngu ngon)$',
    caseSensitive: false,
  );

  static final RegExp _mealCheckRegex = RegExp(
    r'^(an com chua|an gi chua|an sang chua|an trua chua|an toi chua|dang lam gi day|dang lam gi the|dang lam gi vay|lam gi day|lam gi the)$',
    caseSensitive: false,
  );

  static final RegExp _closingAckRegex = RegExp(
    r'^(ok|oke|okay|okie|okela|ok nhe|ok nha|ok anh|ok chi|ok em|ok ban|ok thay|u|uh|uhm|um|uk|ukm|vang|da|da vang|da ok|da em cam on|da ro|da biet|da nhan|ro roi|biet roi|duoc roi|dc roi|tot qua|hay qua|tuyet voi|nhat tri|dong y|haha|hihi|hehe|kaka|huhu|kkk|hi|he|lol)+$',
    caseSensitive: false,
  );

  static String _normalize(String raw) {
    final base = LocalSearchService.normalizeVi(raw)
        .replaceAll(RegExp(r'[^a-z0-9\s\?]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return base;
  }

  static bool _isOnlyEmojiOrSymbols(String raw) {
    final stripped = raw
        .replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '')
        .trim();
    return stripped.isEmpty;
  }

  static bool isSubstantiveText(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || _isOnlyEmojiOrSymbols(trimmed)) return false;
    final norm = _normalize(trimmed);
    if (norm.isEmpty) return false;
    if (_workOrMeaningfulRegex.hasMatch(norm)) return true;
    if (trimmed.contains('?') && !_calloutRegex.hasMatch(norm.replaceAll('?', '').trim()) && !_mealCheckRegex.hasMatch(norm.replaceAll('?', '').trim())) {
      return true;
    }
    if (norm.length > 28) return true;
    final isPhatic = _calloutRegex.hasMatch(norm) ||
        _greetingRegex.hasMatch(norm) ||
        _thanksRegex.hasMatch(norm) ||
        _goodnightRegex.hasMatch(norm) ||
        _mealCheckRegex.hasMatch(norm) ||
        _closingAckRegex.hasMatch(norm);
    return !isPhatic;
  }

  /// Đánh giá toàn bộ đợt tin nhắn mới (`batch`) cùng lịch sử gần đây (`recentConversationMessages`).
  static LocalQuickReplyDecision evaluate({
    required MonitoredTarget target,
    required List<ZaloMessage> batch,
    required List<ZaloMessage> recentConversationMessages,
    required bool canAutoReply,
    required String userDisplayName,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    if (batch.isEmpty) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.silentSkip,
        reason: 'Đợt tin rỗng',
      );
    }

    // 1. Có bất kỳ tệp đính kèm / ảnh / tài liệu nào -> luôn lên AI API
    if (batch.any((m) => m.attachments.isNotEmpty)) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.escalateToAi,
        reason: 'Có tệp đính kèm',
      );
    }

    // 2. Kiểm tra TỪNG tin nhắn trong batch: chỉ cần 1 tin có ý nghĩa thật sự -> lên AI API!
    // (Bảo vệ triệt để trường hợp người gửi nhắn nhiều tin liên tiếp: "ê." + "mai mấy giờ họp?")
    for (final m in batch) {
      if (isSubstantiveText(m.text)) {
        return const LocalQuickReplyDecision(
          action: LocalQuickReplyAction.escalateToAi,
          reason: 'Trong đợt tin có nội dung cần AI xử lý',
        );
      }
    }

    // Kiểm tra thêm chuỗi gộp toàn đợt (tránh ghép từng từ lẻ thành 1 câu có nghĩa)
    final combinedRaw = batch.map((m) => m.text.trim()).where((s) => s.isNotEmpty).join(' ').trim();
    if (combinedRaw.isEmpty) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.silentSkip,
        reason: 'Không có văn bản',
      );
    }
    if (batch.length > 1 && isSubstantiveText(combinedRaw)) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.escalateToAi,
        reason: 'Các tin ghép lại tạo thành câu có nghĩa',
      );
    }

    // 3. Kiểm tra ngữ cảnh 3 phút gần nhất: nếu đối phương vừa gửi 1 tin có nội dung thật
    // mà chưa khép chuyện, thì tin "ê." / "alo" / "ok" lúc này thuộc mạch chat đó -> lên AI API.
    final batchIds = batch.map((m) => m.id).toSet();
    final recentOthers = recentConversationMessages.where((m) {
      if (m.isSelf || batchIds.contains(m.id)) return false;
      final ageSec = current.difference(m.capturedAt).inSeconds;
      return ageSec >= 0 && ageSec <= 180;
    }).toList();
    if (recentOthers.any((m) => isSubstantiveText(m.text))) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.escalateToAi,
        reason: 'Đang trong mạch hội thoại có nghĩa (3 phút gần nhất)',
      );
    }

    // 4. Phân loại ý định của tin ngắn độc lập
    final lastText = batch.last.text.trim();
    final norm = _normalize(lastText).replaceAll('?', '').trim();
    final isEmojiOnly = _isOnlyEmojiOrSymbols(lastText);

    // 4a. Lời kết / xã giao / thả cảm xúc -> KHÔNG trả lời (0 API, tránh lặp vòng)
    if (isEmojiOnly || _closingAckRegex.hasMatch(norm)) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.silentSkip,
        reason: 'Tin xác nhận/cảm xúc ngắn không cần đáp lại',
        intent: 'closing_ack',
      );
    }

    // 4b. Nếu KHÔNG bật tự trả lời -> bỏ qua im lặng (0 API, không đọc giọng nói vô nghĩa)
    if (!canAutoReply) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.silentSkip,
        reason: 'Tin xã giao ngắn khi tắt tự trả lời',
        intent: 'phatic_no_autoreply',
      );
    }

    // 4c. Trong nhóm đông người: KHÔNG tự nhảy vào đáp "ê." / "chào" / "cảm ơn" nếu không nhắc tên chủ máy
    if (target.isGroup && target.autoReplyMode != AutoReplyMode.always) {
      final mentionsMe = _mentionsUser(norm, userDisplayName);
      if (!mentionsMe) {
        return const LocalQuickReplyDecision(
          action: LocalQuickReplyAction.silentSkip,
          reason: 'Tin xã giao trong nhóm không nhắc trực tiếp tới bạn',
          intent: 'group_non_mention',
        );
      }
    }

    // 4d. Chống lặp cục bộ trong 45 giây nếu đối phương nhắn liên tục nhiều tiếng gọi
    final tKey = target.name.trim().toLowerCase();
    final prevLocal = _lastLocalReplyAt[tKey];
    if (prevLocal != null && current.difference(prevLocal).inSeconds < 45) {
      return const LocalQuickReplyDecision(
        action: LocalQuickReplyAction.silentSkip,
        reason: 'Vừa phản hồi cục bộ trong 45 giây qua',
        intent: 'cooldown_skip',
      );
    }

    // 5. Sinh câu trả lời tự nhiên theo đúng hồ sơ phong cách & ngữ cảnh thời gian
    final style = _resolvePersonaStyle(target);
    final seed = current.millisecondsSinceEpoch ~/ 1000 + target.name.length;

    String? reply;
    String intent = '';

    if (_calloutRegex.hasMatch(norm)) {
      intent = 'callout';
      reply = _buildCalloutReply(norm, style, seed);
    } else if (_greetingRegex.hasMatch(norm)) {
      intent = 'greeting';
      reply = _buildGreetingReply(style, current.hour, seed);
    } else if (_thanksRegex.hasMatch(norm)) {
      intent = 'thanks';
      reply = _buildThanksReply(style, seed);
    } else if (_goodnightRegex.hasMatch(norm)) {
      intent = 'goodnight';
      reply = _buildGoodnightReply(style, seed);
    } else if (_mealCheckRegex.hasMatch(norm)) {
      intent = 'meal_check';
      reply = _buildMealCheckReply(norm, style, current.hour, seed);
    }

    if (reply != null && reply.trim().isNotEmpty) {
      _lastLocalReplyAt[tKey] = current;
      return LocalQuickReplyDecision(
        action: LocalQuickReplyAction.replyLocally,
        replyText: reply.trim(),
        reason: 'Phản hồi nhanh 0-token theo phong cách giao tiếp',
        intent: intent,
      );
    }

    // Không khớp mẫu an toàn -> đẩy lên AI API thật để trả lời chính xác
    return const LocalQuickReplyDecision(
      action: LocalQuickReplyAction.escalateToAi,
      reason: 'Chưa khớp mẫu cục bộ an toàn',
    );
  }

  static bool _mentionsUser(String normText, String userDisplayName) {
    if (normText.contains('thay tu') || normText.contains('anh tu') || normText.contains('tu oi')) {
      return true;
    }
    final cleanName = _normalize(userDisplayName);
    if (cleanName.isEmpty) return false;
    final parts = cleanName.split(' ').where((p) => p.length >= 2).toList();
    if (parts.isEmpty) return false;
    final givenName = parts.last;
    return RegExp(r'\b' + RegExp.escape(givenName) + r'\b').hasMatch(normText);
  }

  static _PersonaStyle _resolvePersonaStyle(MonitoredTarget target) {
    final combined = _normalize(
      '${target.name} ${target.myRoleNote} ${target.aiPersonaNotes}',
    );

    // Ưu tiên đọc cặp xưng hô tường minh trong hồ sơ phong cách đã học
    String selfP = 'mình';
    String otherP = 'bạn';
    bool formal = false;
    bool intimate = false;
    bool isTeacherToStudent = false;
    bool isTeacherToParent = false;

    if (RegExp(r'(vo|ba xa|vk|gia dinh|nguoi yeu|chong)').hasMatch(combined)) {
      selfP = 'anh';
      otherP = 'em';
      intimate = true;
    } else if (RegExp(r'(hieu truong|pho hieu truong|pht|bgh|lanh dao|phong gd|so gd|sep|cap tren|chi bo)').hasMatch(combined)) {
      selfP = 'em';
      otherP = combined.contains('co ') ? 'cô' : (combined.contains('thay') ? 'thầy' : 'anh/chị');
      formal = true;
    } else if (RegExp(r'(phu huynh|phhs|bo |me |cha me)').hasMatch(combined)) {
      selfP = 'tôi';
      otherP = 'phụ huynh';
      formal = true;
      isTeacherToParent = true;
    } else if (RegExp(r'(hoc sinh|lop |hs |tro )').hasMatch(combined)) {
      selfP = 'thầy';
      otherP = 'em';
      isTeacherToStudent = true;
    } else if (RegExp(r'(xung em|goi thay|thay )').hasMatch(combined)) {
      selfP = 'em';
      otherP = 'thầy';
      formal = true;
    } else if (RegExp(r'(xung em|goi co|co )').hasMatch(combined)) {
      selfP = 'em';
      otherP = 'cô';
      formal = true;
    } else if (RegExp(r'(xung em|goi chi|chi )').hasMatch(combined)) {
      selfP = 'em';
      otherP = 'chị';
      formal = true;
    } else if (RegExp(r'(xung em|goi anh|anh )').hasMatch(combined)) {
      selfP = 'em';
      otherP = 'anh';
      formal = true;
    } else if (RegExp(r'(xung anh|goi em|em )').hasMatch(combined)) {
      selfP = 'anh';
      otherP = 'em';
    } else if (RegExp(r'(xung chau|goi bac|goi chu|bac |chu )').hasMatch(combined)) {
      selfP = 'cháu';
      otherP = combined.contains('bac') ? 'bác' : 'chú';
      formal = true;
    } else if (RegExp(r'(than mat|thoai mai|ban be|tao|may|ong|ba|bro)').hasMatch(combined)) {
      selfP = 'mình';
      otherP = 'bạn';
      formal = false;
    }

    return _PersonaStyle(
      selfPronoun: selfP,
      otherPronoun: otherP,
      formal: formal,
      intimate: intimate,
      isTeacherToStudent: isTeacherToStudent,
      isTeacherToParent: isTeacherToParent,
    );
  }

  static String _pick(List<String> options, int seed) {
    return options[seed.abs() % options.length];
  }

  static String _buildCalloutReply(String norm, _PersonaStyle s, int seed) {
    if (norm.contains('ranh') || norm.contains('ban')) {
      if (s.formal) {
        return _pick([
          'Dạ ${s.selfPronoun} đang nghe đây ạ, có việc gì thế ${s.otherPronoun}?',
          'Dạ vâng, ${s.selfPronoun} đang cầm máy đây ạ.',
        ], seed);
      }
      if (s.intimate) {
        return _pick([
          'Ơi ${s.otherPronoun}, ${s.selfPronoun} nghe đây.',
          'Đang rảnh đây ${s.otherPronoun}, có gì thế?',
        ], seed);
      }
      return _pick([
        'Đang cầm máy đây, có việc gì thế?',
        'Ơi, nói đi có chuyện gì thế?',
      ], seed);
    }

    if (norm.contains('ngu chua')) {
      if (s.formal) return 'Dạ ${s.selfPronoun} chưa ngủ ạ, có việc gì thế ${s.otherPronoun}?';
      if (s.intimate) return '${s.selfPronoun} chưa ngủ, sao thế ${s.otherPronoun}?';
      return 'Chưa ngủ đâu, có chuyện gì thế?';
    }

    if (s.isTeacherToParent) {
      return _pick([
        'Vâng, thầy nghe đây ạ. Phụ huynh có việc gì cần trao đổi ạ?',
        'Vâng ạ, có việc gì thế phụ huynh?',
      ], seed);
    }
    if (s.isTeacherToStudent) {
      return _pick([
        'Ơi em, có chuyện gì thế?',
        'Thầy nghe đây, có việc gì vậy em?',
      ], seed);
    }
    if (s.formal) {
      return _pick([
        'Dạ ${s.selfPronoun} nghe đây ạ.',
        'Dạ vâng, có việc gì thế ${s.otherPronoun}?',
        'Dạ ${s.otherPronoun} gọi ${s.selfPronoun} ạ?',
      ], seed);
    }
    if (s.intimate) {
      return _pick([
        'Ơi ${s.otherPronoun}, sao thế?',
        'Ơi, ${s.selfPronoun} nghe đây.',
      ], seed);
    }
    if (s.selfPronoun == 'anh' && s.otherPronoun == 'em') {
      return _pick([
        'Ơi em, có việc gì thế?',
        'Anh nghe đây, sao thế em?',
      ], seed);
    }
    return _pick([
      'Ơi, gì thế?',
      'Nghe đây, có chuyện gì thế?',
      'Ơi, sao đấy?',
    ], seed);
  }

  static String _buildGreetingReply(_PersonaStyle s, int hour, int seed) {
    final partOfDay = hour < 11
        ? 'buổi sáng vui vẻ'
        : (hour < 14
            ? 'buổi trưa vui vẻ'
            : (hour < 18 ? 'buổi chiều vui vẻ' : 'buổi tối vui vẻ'));
    if (s.isTeacherToParent) {
      return 'Chào phụ huynh ạ, chúc gia đình $partOfDay ạ.';
    }
    if (s.isTeacherToStudent) {
      return 'Chào em nhé, có việc gì thế em?';
    }
    if (s.formal) {
      return _pick([
        'Dạ ${s.selfPronoun} chào ${s.otherPronoun} ạ!',
        'Dạ ${s.selfPronoun} chào ${s.otherPronoun}, chúc ${s.otherPronoun} $partOfDay ạ.',
      ], seed);
    }
    if (s.intimate) {
      return 'Chào ${s.otherPronoun} nhé, chúc ${s.otherPronoun} $partOfDay!';
    }
    return _pick([
      'Chào ${s.otherPronoun} nhé!',
      'Chào ${s.otherPronoun}, chúc $partOfDay nhé!',
    ], seed);
  }

  static String _buildThanksReply(_PersonaStyle s, int seed) {
    if (s.isTeacherToParent) {
      return 'Dạ không có gì đâu phụ huynh ạ.';
    }
    if (s.isTeacherToStudent) {
      return 'Ừ không có gì đâu em nhé.';
    }
    if (s.formal) {
      return _pick([
        'Dạ không có gì đâu ${s.otherPronoun} ạ.',
        'Dạ vâng, không có gì đâu ạ.',
      ], seed);
    }
    if (s.intimate) {
      return 'Có gì đâu mà cảm ơn ${s.otherPronoun}.';
    }
    return _pick([
      'Không có gì đâu nhé.',
      'Có gì đâu, thoải mái đi.',
    ], seed);
  }

  static String _buildGoodnightReply(_PersonaStyle s, int seed) {
    if (s.formal) {
      return 'Dạ chúc ${s.otherPronoun} ngủ ngon ạ!';
    }
    if (s.intimate) {
      return 'Chúc ${s.otherPronoun} ngủ ngon nhé!';
    }
    return _pick([
      'Chúc ${s.otherPronoun} ngủ ngon nhé!',
      'Ngủ ngon nhé!',
    ], seed);
  }

  static String _buildMealCheckReply(String norm, _PersonaStyle s, int hour, int seed) {
    if (norm.contains('an')) {
      final ate = (hour >= 8 && hour <= 10) || (hour >= 12 && hour <= 16) || hour >= 20;
      if (s.formal) {
        return ate
            ? 'Dạ ${s.selfPronoun} ăn rồi ạ, ${s.otherPronoun} ăn chưa ạ?'
            : 'Dạ ${s.selfPronoun} chuẩn bị ăn ạ, ${s.otherPronoun} ăn chưa ạ?';
      }
      if (s.intimate) {
        return ate
            ? '${s.selfPronoun} ăn rồi, ${s.otherPronoun} ăn chưa?'
            : '${s.selfPronoun} chuẩn bị ăn đây, ${s.otherPronoun} ăn chưa?';
      }
      return ate ? 'Ăn rồi, còn bên đấy ăn chưa?' : 'Chưa, chuẩn bị ăn đây.';
    }
    if (s.formal) {
      return 'Dạ ${s.selfPronoun} đang làm việc chút ạ, có việc gì thế ${s.otherPronoun}?';
    }
    if (s.intimate) {
      return '${s.selfPronoun} đang làm chút việc, sao thế ${s.otherPronoun}?';
    }
    return _pick([
      'Đang ngồi máy chút, có việc gì thế?',
      'Đang rảnh thôi, sao đấy?',
    ], seed);
  }

  /// Sinh tin nhắn hỏi thăm tự động 0-token dự phòng (khi chưa có API hoặc mạng lỗi),
  /// vẫn giữ đúng xưng hô, vai trò, khung giờ và xoay vòng tự nhiên để không bị lặp.
  static String buildProactiveCheckInFallback({
    required MonitoredTarget target,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final style = _resolvePersonaStyle(target);
    final hour = current.hour;
    final seed = current.day * 7 + hour + target.name.length;

    if (hour < 11) {
      if (style.isTeacherToParent) {
        return _pick([
          'Chào buổi sáng phụ huynh ạ, chúc gia đình một ngày mới nhiều sức khỏe và thuận lợi ạ.',
          'Chúc phụ huynh buổi sáng vui vẻ ạ, tình hình học tập ở nhà của cháu dạo này ổn chứ ạ?',
        ], seed);
      }
      if (style.formal) {
        return _pick([
          'Chào buổi sáng ${style.otherPronoun} ạ, chúc ${style.otherPronoun} ngày mới làm việc thuận lợi ạ.',
          'Dạ ${style.selfPronoun} chào ${style.otherPronoun}, chúc ${style.otherPronoun} buổi sáng nhiều năng lượng ạ.',
        ], seed);
      }
      if (style.intimate) {
        return _pick([
          'Chào buổi sáng ${style.otherPronoun} nhé, nhớ ăn sáng đầy đủ đấy!',
          'Sáng nay ${style.otherPronoun} dậy chưa? Chúc ngày mới vui vẻ nhé.',
        ], seed);
      }
      return _pick([
        'Chào buổi sáng nhé, nay có bận nhiều việc không?',
        'Ngày mới vui vẻ nhé, dạo này công việc ổn cả chứ?',
      ], seed);
    }

    if (hour < 14) {
      if (style.formal) {
        return _pick([
          'Dạ ${style.otherPronoun} nghỉ trưa và ăn cơm chưa ạ?',
          'Chúc ${style.otherPronoun} bữa trưa ngon miệng và nghỉ ngơi thoải mái ạ.',
        ], seed);
      }
      if (style.intimate) {
        return _pick([
          'Trưa rồi ${style.otherPronoun} ăn cơm chưa? Nhớ nghỉ trưa chút nhé.',
          'Nghỉ trưa chưa ${style.otherPronoun} ơi, nay ăn gì thế?',
        ], seed);
      }
      return _pick([
        'Trưa rồi ăn cơm chưa đấy?',
        'Nghỉ trưa chút cho đỡ mệt nhé, nay công việc thế nào rồi?',
      ], seed);
    }

    if (hour < 18) {
      if (style.formal) {
        return _pick([
          'Chiều nay công việc của ${style.otherPronoun} vẫn thuận lợi chứ ạ?',
          'Chúc ${style.otherPronoun} buổi chiều làm việc hiệu quả ạ.',
        ], seed);
      }
      if (style.intimate) {
        return _pick([
          'Chiều nay ${style.otherPronoun} có bận lắm không? Xong việc sớm về nghỉ nhé.',
          'Đang làm gì đấy ${style.otherPronoun}, chiều nay đỡ mệt chưa?',
        ], seed);
      }
      return _pick([
        'Chiều nay rảnh không, dạo này tình hình thế nào rồi?',
        'Chiều rồi, công việc hôm nay ổn cả chứ?',
      ], seed);
    }

    if (style.formal) {
      return _pick([
        'Tối rồi ${style.otherPronoun} ăn cơm và nghỉ ngơi chưa ạ? Chúc ${style.otherPronoun} buổi tối vui vẻ ạ.',
        'Chúc ${style.otherPronoun} và gia đình buổi tối thật ấm áp, thư giãn ạ.',
      ], seed);
    }
    if (style.intimate) {
      return _pick([
        'Tối nay ${style.otherPronoun} ăn cơm chưa? Nghỉ ngơi sớm cho đỡ mệt nhé.',
        'Xong hết việc chưa ${style.otherPronoun} ơi, tối nay thoải mái nghỉ ngơi nhé.',
      ], seed);
    }
    return _pick([
      'Tối rồi ăn cơm chưa, hôm nay có chuyện gì vui không?',
      'Chúc buổi tối thư giãn nhé, dạo này khỏe cả chứ?',
    ], seed);
  }
}
