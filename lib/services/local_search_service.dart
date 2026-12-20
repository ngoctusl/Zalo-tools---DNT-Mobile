import 'dart:convert';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/knowledge_file.dart';
import '../models/zalo_message.dart';
import 'message_filter_service.dart';

class RankedKnowledgeChunk {
  final String fileName;
  final String content;
  final double score;
  final bool isTargetScope;

  const RankedKnowledgeChunk({
    required this.fileName,
    required this.content,
    required this.score,
    required this.isTargetScope,
  });
}

class LocalSearchService {
  static const String _dbName = 'zalo_local_rag_v1.db';
  static const int _dbVersion = 1;

  Database? _db;
  bool _ftsEnabled = false;
  bool _initialized = false;

  bool get isReady => _initialized && _db != null;
  bool get isFtsEnabled => _ftsEnabled;

  static const Map<String, String> _viDiacritics = {
    'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
    'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
    'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
    'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
    'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
    'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
    'đ': 'd',
  };

  static const Map<String, List<String>> _abbreviations = {
    'tkb': ['thoi', 'khoa', 'bieu'],
    'gvcn': ['giao', 'vien', 'chu', 'nhiem'],
    'gv': ['giao', 'vien'],
    'bgh': ['ban', 'giam', 'hieu'],
    'sdb': ['so', 'dau', 'bai'],
    'lbg': ['lich', 'bao', 'giang'],
    'hs': ['hoc', 'sinh'],
    'ph': ['phu', 'huynh'],
    'phhs': ['phu', 'huynh', 'hoc', 'sinh'],
    'cv': ['cong', 'van'],
    'vb': ['van', 'ban'],
    'bc': ['bao', 'cao'],
    'dc': ['dong', 'chi'],
    'cm': ['chuyen', 'mon'],
    'tcm': ['to', 'chuyen', 'mon'],
    'kt': ['kiem', 'tra'],
    'hk': ['hoc', 'ky'],
    'hk1': ['hoc', 'ky', '1'],
    'hk2': ['hoc', 'ky', '2'],
    'thcs': ['truong', 'thcs'],
    'gd': ['giao', 'duc'],
    'pgd': ['phong', 'giao', 'duc'],
    'sgd': ['so', 'giao', 'duc'],
    'shcm': ['sinh', 'hoat', 'chuyen', 'mon'],
    'hđsp': ['hoi', 'dong', 'su', 'pham'],
    'hdsp': ['hoi', 'dong', 'su', 'pham'],
    'kehoach': ['ke', 'hoach'],
    'kh': ['ke', 'hoach'],
    'qd': ['quyet', 'dinh'],
    'tb': ['thong', 'bao'],
    'lichhop': ['lich', 'hop'],
    'thidua': ['thi', 'dua'],
    'diem': ['diem', 'so'],
  };

  static const Set<String> _stopWords = {
    'cua', 'va', 'la', 'thi', 'cho', 'voi', 'nhung', 'cac', 'nay', 'kia',
    'khong', 'ko', 'k', 'duoc', 'dc', 'co', 'da', 'se', 'dang', 'roi',
    'em', 'anh', 'chi', 'minh', 'ban', 'toi', 'chau', 'chu', 'bac', 'oi',
    'a', 'nhe', 'nha', 'nhi', 'di', 'len', 'xuong', 'ra', 'vao', 'tu',
    'den', 'tai', 'o', 'tren', 'duoi', 'trong', 'ngoai', 've', 'nao', 'gi',
    'sao', 'the', 'vay', 'nhu', 'de', 'ma', 'neu', 'vi', 'nen', 'hay',
    'hoac', 'con', 'cung', 'moi', 'rat', 'qua', 'lam', 'xem', 'hoi', 'noi',
    'biet', 'chua', 'het', 'luon', 'ok', 'oke', 'okay', 'vang', 'uh', 'uk',
    'cam', 'on',
  };

  static String normalizeVi(String input) {
    if (input.isEmpty) return '';
    final lower = input.toLowerCase();
    final sb = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      sb.write(_viDiacritics[ch] ?? ch);
    }
    return sb
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String buildSearchableText(String raw) {
    final norm = normalizeVi(raw);
    if (norm.isEmpty) return '';
    final parts = norm.split(' ');
    final extras = <String>[];
    for (final tok in parts) {
      final exp = _abbreviations[tok];
      if (exp != null) {
        extras.addAll(exp);
      }
    }
    if (extras.isEmpty) return norm;
    return '$norm ${extras.join(' ')}';
  }

  static List<String> tokenize(String text, {bool expand = true}) {
    final norm = expand ? buildSearchableText(text) : normalizeVi(text);
    if (norm.isEmpty) return const [];
    final out = <String>[];
    for (final tok in norm.split(' ')) {
      if (tok.isEmpty) continue;
      if (tok.length == 1 && !RegExp(r'^[0-9]$').hasMatch(tok)) continue;
      if (_stopWords.contains(tok)) continue;
      out.add(tok);
    }
    return out;
  }

  static Set<String> _bigrams(List<String> tokens) {
    if (tokens.length < 2) return const {};
    final out = <String>{};
    for (var i = 0; i < tokens.length - 1; i++) {
      out.add('${tokens[i]}_${tokens[i + 1]}');
    }
    return out;
  }

  /// Vietnamese diacritic-stripped, abbreviation-expanded BM25 + bigram scorer.
  /// Returns 0.0 when there is zero meaningful token overlap.
  static double scoreBm25Text(
    String queryText,
    String candidateText, {
    String? candidateTitle,
  }) {
    final qTokens = tokenize(queryText);
    if (qTokens.isEmpty) return 0.0;

    final cTokens = tokenize(candidateText);
    final titleTokens = candidateTitle != null && candidateTitle.trim().isNotEmpty
        ? tokenize(candidateTitle)
        : const <String>[];
    if (cTokens.isEmpty && titleTokens.isEmpty) return 0.0;

    final tf = <String, int>{};
    for (final t in cTokens) {
      tf[t] = (tf[t] ?? 0) + 1;
    }
    final titleSet = titleTokens.toSet();

    const k1 = 1.5;
    const b = 0.75;
    const avgDl = 85.0;
    final dl = math.max(1, cTokens.length).toDouble();

    final uniqueQ = qTokens.toSet();
    var score = 0.0;
    var matchedCount = 0;

    for (final qt in uniqueQ) {
      final f = tf[qt] ?? 0;
      final inTitle = titleSet.contains(qt);
      if (f > 0 || inTitle) {
        matchedCount++;
        // Give longer / numeric tokens slightly higher discriminative weight.
        final idfProxy = (qt.length >= 5 || RegExp(r'\d').hasMatch(qt))
            ? 1.6
            : (qt.length >= 3 ? 1.2 : 0.9);
        if (f > 0) {
          final num = f * (k1 + 1.0);
          final den = f + k1 * (1.0 - b + b * (dl / avgDl));
          score += idfProxy * (num / den);
        }
        if (inTitle) {
          score += idfProxy * 1.4;
        }
      }
    }

    if (matchedCount == 0) return 0.0;

    // Bigram phrase bonus for multi-word Vietnamese terms (e.g., "thi dua", "lich hop").
    final qBigrams = _bigrams(qTokens);
    if (qBigrams.isNotEmpty) {
      final cBigrams = _bigrams(cTokens);
      var phraseHits = 0;
      for (final bg in qBigrams) {
        if (cBigrams.contains(bg)) phraseHits++;
      }
      score += phraseHits * 1.35;
    }

    // Coverage ratio bonus so snippets matching more distinct query concepts win.
    final coverage = matchedCount / uniqueQ.length;
    score *= (0.75 + 0.5 * coverage);
    return score;
  }

  static List<String> chunkText(
    String text, {
    int chunkSize = 520,
    int overlap = 80,
  }) {
    final clean = text.trim();
    if (clean.isEmpty) return const [];
    if (clean.length <= chunkSize) return [clean];

    final chunks = <String>[];
    var start = 0;
    while (start < clean.length) {
      var end = math.min(clean.length, start + chunkSize);
      if (end < clean.length) {
        // Prefer breaking on newline or sentence boundary inside the last 140 chars.
        final searchFrom = math.max(start + 180, end - 140);
        final nl = clean.lastIndexOf('\n', end);
        if (nl >= searchFrom) {
          end = nl;
        } else {
          final dot = clean.lastIndexOf('. ', end);
          if (dot >= searchFrom) {
            end = dot + 1;
          } else {
            final sp = clean.lastIndexOf(' ', end);
            if (sp >= searchFrom) {
              end = sp;
            }
          }
        }
      }
      final slice = clean.substring(start, end).trim();
      if (slice.isNotEmpty) chunks.add(slice);
      if (end >= clean.length) break;
      final nextStart = end - overlap;
      start = nextStart > start ? nextStart : end;
    }
    return chunks;
  }

  /// Pure-Dart BM25 chunk ranker for knowledge files.
  /// Strictly skips 0-score chunks/files so irrelevant files spend 0 prompt tokens.
  static List<RankedKnowledgeChunk> rankKnowledgeFilesInMemory({
    required List<KnowledgeFile> targetFiles,
    required List<KnowledgeFile> globalFiles,
    required String queryText,
    int maxChunks = 6,
    int maxTotalChars = 6000,
  }) {
    final qTokens = tokenize(queryText);
    if (qTokens.isEmpty) return const [];

    final scored = <RankedKnowledgeChunk>[];

    void processList(List<KnowledgeFile> files, bool isTarget) {
      for (final f in files) {
        final raw = f.contentText.trim();
        if (raw.isEmpty) continue;
        final chunks = chunkText(raw, chunkSize: 520, overlap: 80);
        for (final ch in chunks) {
          var s = scoreBm25Text(queryText, ch, candidateTitle: f.name);
          if (s <= 0.0) continue;
          if (isTarget) s *= 1.15;
          scored.add(
            RankedKnowledgeChunk(
              fileName: f.name,
              content: ch,
              score: s,
              isTargetScope: isTarget,
            ),
          );
        }
      }
    }

    processList(targetFiles, true);
    processList(globalFiles, false);

    if (scored.isEmpty) return const [];
    scored.sort((a, b) => b.score.compareTo(a.score));

    final picked = <RankedKnowledgeChunk>[];
    final perFileCount = <String, int>{};
    var usedChars = 0;

    for (final item in scored) {
      if (picked.length >= maxChunks) break;
      final fCount = perFileCount[item.fileName] ?? 0;
      if (fCount >= 3) continue; // Keep diversity across files.
      if (usedChars + item.content.length > maxTotalChars && picked.isNotEmpty) {
        continue;
      }
      picked.add(item);
      perFileCount[item.fileName] = fCount + 1;
      usedChars += item.content.length + item.fileName.length + 24;
    }
    return picked;
  }

  /// Checks whether a phone-notification batch that was already answered by
  /// Kotlin native service actually needs a second Flutter `analyzeMessages` API call.
  static bool needsDeepAnalysisAfterNativeReply(List<ZaloMessage> batch) {
    if (batch.isEmpty) return false;
    var totalLen = 0;
    for (final m in batch) {
      if (m.attachments.isNotEmpty) return true;
      final t = m.text.trim();
      totalLen += t.length;
      final norm = normalizeVi(t);
      if (RegExp(
        r'\b(hop|lich|hen|han|nop|bao cao|cong van|van ban|ke hoach|quyet dinh|thong bao|tai lieu|file|pdf|docx|xlsx|bieu mau|mau|gui em|gui anh|gui chi|gui lai|file dau|xin xem|xem cai|khoi nghiep|cccd|dinh danh|diem|thi|kiem tra|ngay mai|thu [2-7]|chu nhat|\d{1,2}h|\d{1,2}:\d{2}|\d{1,2}/\d{1,2})\b',
      ).hasMatch(norm)) {
        return true;
      }
    }
    return totalLen >= 85;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final dbDir = await getDatabasesPath();
      final dbPath = p.join(dbDir, _dbName);
      _db = await openDatabase(
        dbPath,
        version: _dbVersion,
        onCreate: (db, version) async {
          await _createTables(db);
        },
        onOpen: (db) async {
          await _ensureFtsState(db);
        },
      );
    } catch (_) {
      _db = null;
      _ftsEnabled = false;
    }
  }

  Future<void> _createTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        msg_id TEXT PRIMARY KEY,
        target_key TEXT NOT NULL,
        target_name TEXT NOT NULL,
        sender TEXT NOT NULL,
        sender_role TEXT NOT NULL DEFAULT '',
        text TEXT NOT NULL,
        time_label TEXT NOT NULL DEFAULT '',
        is_self INTEGER NOT NULL DEFAULT 0,
        captured_at INTEGER NOT NULL,
        attachments_json TEXT NOT NULL DEFAULT '[]',
        norm_text TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_target_time ON messages(target_key, captured_at)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS session_summaries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        target_key TEXT NOT NULL,
        target_name TEXT NOT NULL,
        summary TEXT NOT NULL,
        key_points TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        msg_count INTEGER NOT NULL DEFAULT 0,
        norm_text TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_sessions_target_time ON session_summaries(target_key, created_at DESC)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS knowledge_chunks (
        chunk_id TEXT PRIMARY KEY,
        scope_key TEXT NOT NULL,
        file_id TEXT NOT NULL,
        file_name TEXT NOT NULL,
        chunk_index INTEGER NOT NULL,
        content TEXT NOT NULL,
        norm_text TEXT NOT NULL DEFAULT '',
        embedding TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_kb_scope ON knowledge_chunks(scope_key, file_id)',
    );

    try {
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts
        USING fts4(msg_id, target_key, norm_text)
      ''');
      await db.execute('''
        CREATE VIRTUAL TABLE IF NOT EXISTS knowledge_chunks_fts
        USING fts4(chunk_id, scope_key, norm_text)
      ''');
      _ftsEnabled = true;
    } catch (_) {
      _ftsEnabled = false;
    }
  }

  Future<void> _ensureFtsState(Database db) async {
    try {
      await db.rawQuery('SELECT count(*) FROM messages_fts LIMIT 1');
      _ftsEnabled = true;
    } catch (_) {
      try {
        await db.execute('''
          CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts
          USING fts4(msg_id, target_key, norm_text)
        ''');
        await db.execute('''
          CREATE VIRTUAL TABLE IF NOT EXISTS knowledge_chunks_fts
          USING fts4(chunk_id, scope_key, norm_text)
        ''');
        _ftsEnabled = true;
      } catch (_) {
        _ftsEnabled = false;
      }
    }
  }

  Future<void> indexMessages(List<ZaloMessage> msgs) async {
    final db = _db;
    if (db == null || msgs.isEmpty) return;
    try {
      final batch = db.batch();
      var count = 0;
      for (final m in msgs) {
        // Keep meaningful incoming messages and non-trivial self replies.
        final useful = m.isSelf
            ? (m.text.trim().length >= 5 || m.attachments.isNotEmpty)
            : MessageFilterService.isUsefulMessage(m);
        if (!useful) continue;

        final targetKey = m.targetName.trim().toLowerCase();
        if (targetKey.isEmpty || m.id.trim().isEmpty) continue;
        final attNames = m.attachments.map((a) => a.name).join(' ');
        final norm = buildSearchableText('${m.sender} ${m.text} $attNames');
        final attJson = jsonEncode(m.attachments.map((a) => a.toJson()).toList());

        batch.insert(
          'messages',
          {
            'msg_id': m.id,
            'target_key': targetKey,
            'target_name': m.targetName,
            'sender': m.sender,
            'sender_role': m.senderRole,
            'text': m.text,
            'time_label': m.timeLabel,
            'is_self': m.isSelf ? 1 : 0,
            'captured_at': m.capturedAt.millisecondsSinceEpoch,
            'attachments_json': attJson,
            'norm_text': norm,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        if (_ftsEnabled) {
          batch.delete('messages_fts', where: 'msg_id = ?', whereArgs: [m.id]);
          batch.insert('messages_fts', {
            'msg_id': m.id,
            'target_key': targetKey,
            'norm_text': norm,
          });
        }
        count++;
      }
      if (count > 0) {
        await batch.commit(noResult: true);
      }
    } catch (_) {
      // Never block main workflow on local index write failure.
    }
  }

  Future<void> saveSessionSummary({
    required String targetName,
    required String summary,
    List<String> keyPoints = const [],
    int msgCount = 0,
  }) async {
    final db = _db;
    final cleanSummary = summary.trim();
    final targetKey = targetName.trim().toLowerCase();
    if (db == null || targetKey.isEmpty || cleanSummary.length < 12) return;
    try {
      final latest = await db.query(
        'session_summaries',
        columns: ['summary'],
        where: 'target_key = ?',
        whereArgs: [targetKey],
        orderBy: 'created_at DESC',
        limit: 1,
      );
      if (latest.isNotEmpty) {
        final prev = (latest.first['summary'] as String? ?? '').trim();
        if (prev.toLowerCase() == cleanSummary.toLowerCase()) return;
      }

      final kpStr = keyPoints
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(4)
          .join(' | ');
      final norm = buildSearchableText('$cleanSummary $kpStr');
      await db.insert('session_summaries', {
        'target_key': targetKey,
        'target_name': targetName.trim(),
        'summary': cleanSummary,
        'key_points': kpStr,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'msg_count': msgCount,
        'norm_text': norm,
      });

      // Cap to 30 latest sessions per target.
      await db.rawDelete(
        '''
        DELETE FROM session_summaries
        WHERE target_key = ? AND id NOT IN (
          SELECT id FROM session_summaries
          WHERE target_key = ?
          ORDER BY created_at DESC
          LIMIT 80
        )
        ''',
        [targetKey, targetKey],
      );
    } catch (_) {}
  }

  Future<List<String>> getRecentSessionSummaries(
    String targetName, {
    int limit = 3,
  }) async {
    final db = _db;
    final targetKey = targetName.trim().toLowerCase();
    if (db == null || targetKey.isEmpty) return const [];
    try {
      final rows = await db.query(
        'session_summaries',
        where: 'target_key = ?',
        whereArgs: [targetKey],
        orderBy: 'created_at DESC',
        limit: limit,
      );
      if (rows.isEmpty) return const [];
      final out = <String>[];
      for (final row in rows.reversed) {
        final ts = (row['created_at'] as num?)?.toInt() ?? 0;
        final dt = DateTime.fromMillisecondsSinceEpoch(ts);
        final label =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        final sum = (row['summary'] as String? ?? '').trim();
        final kp = (row['key_points'] as String? ?? '').trim();
        if (sum.isEmpty) continue;
        out.add(kp.isNotEmpty ? '[$label] $sum (Ý chính: $kp)' : '[$label] $sum');
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Lấy tóm tắt phiên trong một khoảng thời gian cụ thể (ví dụ "tháng rồi", "tuần trước").
  /// Nếu trong khoảng đó chưa có bản ghi nào thì tự fallback sang các tóm tắt gần nhất.
  Future<List<String>> getSessionSummariesInRange(
    String targetName, {
    int? fromMs,
    int? toMs,
    int limit = 8,
    bool allowRecentFallback = false,
  }) async {
    final db = _db;
    final targetKey = targetName.trim().toLowerCase();
    if (db == null || targetKey.isEmpty) return const [];
    try {
      List<Map<String, Object?>> rows;
      if (fromMs != null && toMs != null) {
        rows = await db.query(
          'session_summaries',
          where: 'target_key = ? AND created_at >= ? AND created_at <= ?',
          whereArgs: [targetKey, fromMs, toMs],
          orderBy: 'created_at DESC',
          limit: limit,
        );
      } else {
        rows = const [];
      }
      if (rows.isEmpty && (fromMs == null || allowRecentFallback)) {
        rows = await db.query(
          'session_summaries',
          where: 'target_key = ?',
          whereArgs: [targetKey],
          orderBy: 'created_at DESC',
          limit: limit,
        );
      }
      if (rows.isEmpty) return const [];
      final out = <String>[];
      for (final row in rows.reversed) {
        final ts = (row['created_at'] as num?)?.toInt() ?? 0;
        final dt = DateTime.fromMillisecondsSinceEpoch(ts);
        final label =
            '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        final sum = (row['summary'] as String? ?? '').trim();
        final kp = (row['key_points'] as String? ?? '').trim();
        if (sum.isEmpty) continue;
        out.add(kp.isNotEmpty ? '[$label] $sum (Ý chính: $kp)' : '[$label] $sum');
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Nhận diện mốc thời gian tiếng Việt đa dạng (từ hôm nay, dạo gần đây, N tháng trước, năm ngoái, năm YYYY, học kỳ...).
  static ({DateTime from, DateTime to, String label})? parseVietnameseTimeRange(
    String query,
    DateTime now,
  ) {
    final q = normalizeVi(query)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9/\-\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // 1. Tháng cụ thể kèm năm: "thang 10 nam ngoai", "thang 3/2025", "thang 11 nam 2025"
    final monthWithLastYear = RegExp(
      r'\bthang\s*(1[0-2]|0?[1-9])\s*(?:nam\s*(ngoai|truoc|vua roi))\b',
    ).firstMatch(q);
    if (monthWithLastYear != null) {
      final m = int.tryParse(monthWithLastYear.group(1) ?? '');
      if (m != null && m >= 1 && m <= 12) {
        final y = now.year - 1;
        final nextM = m == 12 ? 1 : m + 1;
        final nextY = m == 12 ? y + 1 : y;
        return (
          from: DateTime(y, m, 1),
          to: DateTime(nextY, nextM, 1).subtract(const Duration(seconds: 1)),
          label: 'Tháng $m/$y',
        );
      }
    }

    final monthWithExplicitYear = RegExp(
      r'\bthang\s*(1[0-2]|0?[1-9])\s*(?:/|-|nam)\s*(20\d{2})\b',
    ).firstMatch(q);
    if (monthWithExplicitYear != null) {
      final m = int.tryParse(monthWithExplicitYear.group(1) ?? '');
      final y = int.tryParse(monthWithExplicitYear.group(2) ?? '');
      if (m != null && y != null && m >= 1 && m <= 12) {
        final nextM = m == 12 ? 1 : m + 1;
        final nextY = m == 12 ? y + 1 : y;
        return (
          from: DateTime(y, m, 1),
          to: DateTime(nextY, nextM, 1).subtract(const Duration(seconds: 1)),
          label: 'Tháng $m/$y',
        );
      }
    }

    // 2. "N thang truoc / cach day N thang / N tuan truoc / N ngay truoc"
    final nMonthsAgo = RegExp(
      r'\b(\d{1,2})\s*thang\s*(truoc|qua|vua qua|gan day|nay)\b',
    ).firstMatch(q);
    if (nMonthsAgo != null) {
      final n = (int.tryParse(nMonthsAgo.group(1) ?? '') ?? 1).clamp(1, 36);
      final totalMonths = now.year * 12 + (now.month - 1) - n;
      final targetY = totalMonths ~/ 12;
      final targetM = (totalMonths % 12) + 1;
      if (nMonthsAgo.group(2) == 'nay' || nMonthsAgo.group(2) == 'gan day' || nMonthsAgo.group(2) == 'qua') {
        return (
          from: DateTime(targetY, targetM, now.day.clamp(1, 28)),
          to: now,
          label: '$n tháng gần đây',
        );
      }
      final nextM = targetM == 12 ? 1 : targetM + 1;
      final nextY = targetM == 12 ? targetY + 1 : targetY;
      return (
        from: DateTime(targetY, targetM, 1),
        to: DateTime(nextY, nextM, 1).subtract(const Duration(seconds: 1)),
        label: 'Tháng $targetM/$targetY ($n tháng trước)',
      );
    }

    if (RegExp(r'\b(vai thang truoc|may thang truoc|may thang qua|vai thang gan day)\b')
        .hasMatch(q)) {
      return (
        from: now.subtract(const Duration(days: 120)),
        to: now,
        label: 'Vài tháng gần đây (~4 tháng)',
      );
    }

    final nWeeksAgo = RegExp(r'\b(\d{1,2})\s*tuan\s*(truoc|qua|nay)\b').firstMatch(q);
    if (nWeeksAgo != null) {
      final n = (int.tryParse(nWeeksAgo.group(1) ?? '') ?? 1).clamp(1, 52);
      return (
        from: now.subtract(Duration(days: n * 7)),
        to: now,
        label: '$n tuần qua',
      );
    }

    final nDaysAgo = RegExp(r'\b(\d{1,3})\s*(ngay|hom)\s*(truoc|qua|nay)\b').firstMatch(q);
    if (nDaysAgo != null) {
      final n = (int.tryParse(nDaysAgo.group(1) ?? '') ?? 1).clamp(1, 365);
      return (
        from: now.subtract(Duration(days: n)),
        to: now,
        label: '$n ngày qua',
      );
    }

    // 3. Tháng trước / Tháng này / Tháng 1..12
    if (RegExp(r'\b(thang roi|thang truoc|thang vua roi|thang qua)\b')
        .hasMatch(q)) {
      final prevMonth = now.month == 1 ? 12 : now.month - 1;
      final prevYear = now.month == 1 ? now.year - 1 : now.year;
      final from = DateTime(prevYear, prevMonth, 1);
      final to = DateTime(now.year, now.month, 1)
          .subtract(const Duration(seconds: 1));
      return (from: from, to: to, label: 'Tháng $prevMonth/$prevYear');
    }
    final monthMatch = RegExp(r'\bthang\s*(1[0-2]|0?[1-9])\b').firstMatch(q);
    if (monthMatch != null) {
      final m = int.tryParse(monthMatch.group(1) ?? '');
      if (m != null && m >= 1 && m <= 12) {
        final y = m > now.month ? now.year - 1 : now.year;
        final nextM = m == 12 ? 1 : m + 1;
        final nextY = m == 12 ? y + 1 : y;
        return (
          from: DateTime(y, m, 1),
          to: DateTime(nextY, nextM, 1).subtract(const Duration(seconds: 1)),
          label: 'Tháng $m/$y',
        );
      }
    }
    if (RegExp(r'\b(thang nay|hoat dong thang|tong ket thang)\b').hasMatch(q)) {
      return (
        from: DateTime(now.year, now.month, 1),
        to: now,
        label: 'Tháng ${now.month}/${now.year}',
      );
    }

    // 4. Năm ngoái / Năm YYYY / Học kỳ / Đầu năm / Cuối năm
    if (RegExp(r'\b(nam ngoai|nam truoc|nam vua roi|ca nam truoc)\b').hasMatch(q)) {
      final y = now.year - 1;
      return (
        from: DateTime(y, 1, 1),
        to: DateTime(y, 12, 31, 23, 59, 59),
        label: 'Năm $y',
      );
    }
    final explicitYear = RegExp(r'\bnam\s*(20\d{2})\b').firstMatch(q);
    if (explicitYear != null) {
      final y = int.tryParse(explicitYear.group(1) ?? '');
      if (y != null) {
        return (
          from: DateTime(y, 1, 1),
          to: DateTime(y, 12, 31, 23, 59, 59),
          label: 'Năm $y',
        );
      }
    }
    if (RegExp(r'\b(hoc ky 1|hk1|ky 1)\b').hasMatch(q)) {
      final startY = now.month >= 9 ? now.year : now.year - 1;
      return (
        from: DateTime(startY, 9, 1),
        to: DateTime(startY, 12, 31, 23, 59, 59),
        label: 'Học kỳ I ($startY)',
      );
    }
    if (RegExp(r'\b(hoc ky 2|hk2|ky 2)\b').hasMatch(q)) {
      final y = now.month >= 9 ? now.year : now.year;
      return (
        from: DateTime(y, 1, 1),
        to: DateTime(y, 5, 31, 23, 59, 59),
        label: 'Học kỳ II ($y)',
      );
    }
    if (RegExp(r'\b(dau nam)\b').hasMatch(q)) {
      final y = now.month <= 3 ? now.year - 1 : now.year;
      return (
        from: DateTime(y, 1, 1),
        to: DateTime(y, 4, 30, 23, 59, 59),
        label: 'Đầu năm $y',
      );
    }
    if (RegExp(r'\b(cuoi nam)\b').hasMatch(q)) {
      final y = now.month < 10 ? now.year - 1 : now.year;
      return (
        from: DateTime(y, 10, 1),
        to: DateTime(y, 12, 31, 23, 59, 59),
        label: 'Cuối năm $y',
      );
    }

    // 5. Tuần / Hôm qua / Hôm nay / Dạo gần đây / Thời điểm này
    // Lưu ý thực tế tiếng Việt: hỏi "tuần rồi / cả tuần / tuần qua" vào cuối tuần (VD Thứ 6-CN)
    // thường bao hàm cả 7 ngày vừa qua (tuần này) lẫn tuần trước — không được cắt cụt ở Chủ nhật trước!
    if (RegExp(r'\b(ca tuan|tuan roi|tuan vua roi|tuan qua|tuan truoc)\b')
        .hasMatch(q)) {
      final startOfThisWeek = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      final from = startOfThisWeek.subtract(const Duration(days: 7));
      return (from: from, to: now, label: 'Tuần vừa qua & gần đây');
    }
    if (RegExp(r'\b(tuan nay)\b').hasMatch(q)) {
      final startOfThisWeek = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      return (from: startOfThisWeek, to: now, label: 'Tuần này');
    }
    if (RegExp(r'\b(hom qua)\b').hasMatch(q)) {
      final yest = DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 1));
      return (
        from: yest,
        to: DateTime(yest.year, yest.month, yest.day, 23, 59, 59),
        label: 'Hôm qua',
      );
    }
    if (RegExp(
      r'\b(thoi diem nay|hien tai|luc nay|dao nay|dao gan day|gan day|moi day|may hom nay|vai hom nay|may ngay nay)\b',
    ).hasMatch(q)) {
      return (
        from: now.subtract(const Duration(days: 14)),
        to: now,
        label: 'Dạo gần đây (14 ngày qua)',
      );
    }
    if (RegExp(r'\b(hom nay|sang nay|chieu nay|toi nay)\b').hasMatch(q)) {
      return (
        from: DateTime(now.year, now.month, now.day),
        to: now,
        label: 'Hôm nay',
      );
    }
    return null;
  }

  /// Trích xuất tên người được nhắc trong câu hỏi (VD: "khang", "đ/c hùng", "cô thương").
  static List<String> extractMentionedPeople(String query) {
    final norm = normalizeVi(query)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9/\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (norm.isEmpty) return const [];

    const stopWords = {
      'nay', 'do', 'kia', 'nao', 'truong', 'nhom', 'nha', 'minh', 'ban', 'toi',
      'ngay', 'hom', 'thang', 'tuan', 'nam', 'ngoai', 'vua', 'qua', 'gi', 'khong',
      'ko', 'co', 'tin', 'nhan', 'viec', 'thong', 'bao', 'moi', 'het', 'chua',
      'roi', 'sau', 'truoc', 'giao', 'vien', 'hoc', 'sinh', 'phu', 'huynh',
      'hieu', 'pho', 'lop', 'to', 'day', 'nguoi', 'ai', 'sao', 'the', 'van',
      'tai', 'lieu', 'file', 'anh', 'cong', 'ke', 'hoach', 'quyet', 'dinh',
      'lich', 'hop', 'cao', 'thi', 'dua', 'hoat', 'dong', 'su', 'kien',
      'chuyen', 'vu', 'de', 'gui', 'nop', 'so', 'phong', 'bo', 'uy', 'ubnd',
      'hdnd', 'bgh', 'tcm', 'pgd', 'sgd',
    };
    const titleSafeNames = {'tuan', 'nam', 'anh', 'minh', 'thang'};

    final found = <String>[];
    void addCandidate(String raw, {bool fromTitle = false}) {
      final parts = raw
          .trim()
          .split(' ')
          .where(
            (p) =>
                p.length >= 2 &&
                (!stopWords.contains(p) || (fromTitle && titleSafeNames.contains(p))),
          )
          .toList();
      if (parts.isEmpty) return;
      final joined = parts.join(' ');
      if (joined.length >= 2 && !found.contains(joined)) {
        found.add(joined);
      }
    }

    // Mẫu chức vụ lãnh đạo/trường học (VD: "thầy hiệu trưởng" -> khớp "Chú Hùng HT MB (Trưởng nhóm)")
    if (RegExp(r'\b(hieu truong|thay ht|co ht|chu ht|bac ht)\b').hasMatch(norm)) {
      found.add('__role_ht__');
    }
    if (RegExp(r'\b(hieu pho|pho hieu truong|thay pht|co pht|thay hp|co hp)\b').hasMatch(norm)) {
      found.add('__role_pht__');
    }
    if (RegExp(r'\b(to truong|ttcm)\b').hasMatch(norm)) {
      found.add('__role_ttcm__');
    }
    if (RegExp(r'\b(chu tich cong doan|ctcd)\b').hasMatch(norm)) {
      found.add('__role_ctcd__');
    }
    if (RegExp(r'\b(bi thu chi bo|bi thu)\b').hasMatch(norm)) {
      found.add('__role_bt__');
    }

    // Mẫu 0 (có dấu chính xác): "cô <tên>" để tránh nhầm "có <từ>" ("có công văn gì") thành "cô"!
    final lowerOrig = query.toLowerCase();
    for (final m in RegExp(
      r'(?:^|\s)cô\s+([^\s.,;?!]{2,16}(?:\s+[^\s.,;?!]{2,16})?)',
    ).allMatches(lowerOrig)) {
      final cleanP = normalizeVi(m.group(1) ?? '')
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z\s]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      addCandidate(cleanP, fromTitle: true);
    }

    // Mẫu 1: Danh xưng + 1-2 từ tên ("d/c hung", "dong chi le thuong", "thay tu", "chu hung")
    for (final m in RegExp(
      r'\b(?:thay|anh|chi|chu|bac|em|ong|ba|dong chi|d/c|dc)\s+([a-z]{2,14}(?:\s+[a-z]{2,14})?)\b',
    ).allMatches(norm)) {
      addCandidate(m.group(1) ?? '', fromTitle: true);
    }

    // Mẫu 2: Tên đứng trước động từ nhắn/gửi/báo ("khang co nhan", "hung gui", "thuong bao")
    for (final m in RegExp(
      r'\b([a-z]{2,14})\s+(?:co\s+)?(?:nhan|gui|bao|dan|hoi|noi|nhac|thong bao|dang)\b',
    ).allMatches(norm)) {
      addCandidate(m.group(1) ?? '');
    }

    // Mẫu 3: "tu <tên>" / "cua <tên>" ("thong bao tu hung", "tin nhan cua khang")
    for (final m in RegExp(
      r'\b(?:tu|cua)\s+(?:co|thay|anh|chi|chu|bac|em|dong chi|d/c|dc)?\s*([a-z]{2,14})\b',
    ).allMatches(norm)) {
      addCandidate(m.group(1) ?? '');
    }

    return found;
  }

  /// So khớp tên người hiển thị trên Zalo (VD: "A Khang Gv MB", "Chú Hùng HT MB")
  /// với tên người được nhắc trong câu hỏi (VD: "khang", "hùng").
  static String describeMentionedPerson(String token) {
    switch (token) {
      case '__role_ht__':
        return 'Hiệu trưởng (HT / Trưởng nhóm)';
      case '__role_pht__':
        return 'Phó Hiệu trưởng (PHT / Phó nhóm)';
      case '__role_ttcm__':
        return 'Tổ trưởng chuyên môn';
      case '__role_ctcd__':
        return 'Chủ tịch Công đoàn';
      case '__role_bt__':
        return 'Bí thư';
      default:
        return token;
    }
  }

  static bool senderMatchesPerson(
    String senderName,
    String queryPerson, {
    String senderRole = '',
  }) {
    final combinedSender = '$senderName $senderRole';
    final sNorm = normalizeVi(combinedSender)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (sNorm.isEmpty || queryPerson.trim().isEmpty) return false;

    if (queryPerson == '__role_ht__') {
      return RegExp(r'\b(ht|hieu truong|truong nhom)\b').hasMatch(sNorm);
    }
    if (queryPerson == '__role_pht__') {
      return RegExp(r'\b(pht|hp|pho hieu truong|hieu pho|pho nhom)\b').hasMatch(sNorm);
    }
    if (queryPerson == '__role_ttcm__') {
      return RegExp(r'\b(ttcm|to truong)\b').hasMatch(sNorm);
    }
    if (queryPerson == '__role_ctcd__') {
      return RegExp(r'\b(ctcd|cong doan)\b').hasMatch(sNorm);
    }
    if (queryPerson == '__role_bt__') {
      return RegExp(r'\b(bi thu|chi bo)\b').hasMatch(sNorm);
    }

    final qNorm = normalizeVi(queryPerson)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (qNorm.isEmpty) return false;
    if (sNorm == qNorm) return true;
    final qTokens = qNorm.split(' ').where((t) => t.length >= 2).toList();
    if (qTokens.isEmpty) return false;
    return qTokens.every(
      (qt) => RegExp(r'\b' + RegExp.escape(qt) + r'\b').hasMatch(sNorm),
    );
  }

  static const Set<String> _genericOverviewTokens = {
    'truong', 'thcs', 'thpt', 'thang', 'tuan', 'ngay', 'hom', 'qua',
    'nay', 'roi', 'truoc', 'vua', 'vu', 'chuyen', 'viec', 'thong',
    'bao', 'moi', 'gi', 'khong', 'ko', 'co', 'nao', 'nhom', 'nha',
    'lop', 'to', 'bgh', 'cong', 'doan', 'chi', 'bo', 'dong',
    'nghiep', 'tai', 'lieu', 'van', 'ban', 'ke', 'hoach', 'lich',
    'hop', 'tinh', 'hinh', 'tom', 'tat', 'tong', 'ket', 'hoat',
    'dien', 'bien', 'su', 'kien', 'noi', 'bat', 'dac', 'biet',
    'xay', 'ra', 'nhi', 'the', 'sao', 'chua', 'het', 'xem',
    'thoi', 'diem', 'hien', 'dao', 'gan', 'day', 'nam', 'ngoai',
  };

  /// Phân biệt câu hỏi tổng quan ("tháng rồi trường có vụ gì không", "tổng kết hoạt động tháng")
  /// với câu hỏi tra cứu chi tiết ("dạo gần đây khang có nhắn gì không", "mẫu biên bản số 12").
  static bool isBroadOverviewQuery(String query) {
    if (extractMentionedPeople(query).isNotEmpty) return false;
    final norm = normalizeVi(query).toLowerCase();
    final hasBroadPhrase = RegExp(
      r'\b(co vu gi|co chuyen gi|co gi moi|co viec gi|co tin gi|co thong bao gi|co lich gi|co cong van gi|tinh hinh|tom tat|tong hop|tong ket|hoat dong|dien bien|co van de gi|co su kien gi)\b',
    ).hasMatch(norm);
    final hasTimeRange = parseVietnameseTimeRange(query, DateTime.now()) != null;
    if (!hasBroadPhrase && !hasTimeRange) return false;
    final tokens = tokenize(query)
        .where((t) => !_genericOverviewTokens.contains(t) && t.length >= 2)
        .where((t) => !RegExp(r'^\d{1,4}$').hasMatch(t))
        .toList();
    return tokens.length <= 1;
  }

  Future<void> syncKnowledgeFiles({
    required String scopeKey,
    required List<KnowledgeFile> files,
  }) async {
    final db = _db;
    if (db == null) return;
    final normScope = scopeKey.trim().toLowerCase();
    try {
      final batch = db.batch();
      batch.delete(
        'knowledge_chunks',
        where: 'scope_key = ?',
        whereArgs: [normScope],
      );
      if (_ftsEnabled) {
        batch.delete(
          'knowledge_chunks_fts',
          where: 'scope_key = ?',
          whereArgs: [normScope],
        );
      }
      for (final f in files) {
        final raw = f.contentText.trim();
        if (raw.isEmpty) continue;
        final chunks = chunkText(raw, chunkSize: 520, overlap: 80);
        for (var i = 0; i < chunks.length; i++) {
          final cid = '${normScope}::${f.id}::$i';
          final norm = buildSearchableText('${f.name} ${chunks[i]}');
          batch.insert(
            'knowledge_chunks',
            {
              'chunk_id': cid,
              'scope_key': normScope,
              'file_id': f.id,
              'file_name': f.name,
              'chunk_index': i,
              'content': chunks[i],
              'norm_text': norm,
              'embedding': '',
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          if (_ftsEnabled) {
            batch.insert('knowledge_chunks_fts', {
              'chunk_id': cid,
              'scope_key': normScope,
              'norm_text': norm,
            });
          }
        }
      }
      await batch.commit(noResult: true);
    } catch (_) {}
  }

  /// Fast hybrid FTS4 candidate lookup + Dart BM25 reranking + ±neighborWindow
  /// chronological context window from SQLite.
  Future<List<ZaloMessage>> searchMessagesWithContext({
    required String targetName,
    required String query,
    int topK = 5,
    int neighborWindow = 2,
    Set<String> excludeIds = const {},
  }) async {
    final db = _db;
    final targetKey = targetName.trim().toLowerCase();
    final qTokens = tokenize(query);
    if (db == null || targetKey.isEmpty || qTokens.isEmpty) return const [];

    try {
      List<Map<String, Object?>> candidateRows = const [];
      if (_ftsEnabled) {
        final safeTokens = qTokens
            .where((t) => RegExp(r'^[a-z0-9]+$').hasMatch(t) && t.length >= 2)
            .toSet()
            .take(10)
            .toList();
        if (safeTokens.isNotEmpty) {
          final matchExpr = safeTokens.join(' OR ');
          try {
            candidateRows = await db.rawQuery(
              '''
              SELECT m.* FROM messages m
              INNER JOIN messages_fts f ON m.msg_id = f.msg_id
              WHERE m.target_key = ? AND f.norm_text MATCH ?
              ORDER BY m.captured_at DESC
              LIMIT 120
              ''',
              [targetKey, matchExpr],
            );
          } catch (_) {
            candidateRows = const [];
          }
        }
      }

      if (candidateRows.isEmpty) {
        candidateRows = await db.query(
          'messages',
          where: 'target_key = ?',
          whereArgs: [targetKey],
          orderBy: 'captured_at DESC',
          limit: 200,
        );
      }

      if (candidateRows.isEmpty) return const [];

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final scored = <({Map<String, Object?> row, double score})>[];
      for (final row in candidateRows) {
        final id = row['msg_id'] as String? ?? '';
        if (excludeIds.contains(id)) continue;
        final text = row['text'] as String? ?? '';
        final sender = row['sender'] as String? ?? '';
        var s = scoreBm25Text(query, '$sender $text');
        if (s <= 0.0) continue;
        // Mild recency boost (up to +20% for recent 7-day messages).
        final capMs = (row['captured_at'] as num?)?.toInt() ?? 0;
        final ageDays = math.max(0.0, (nowMs - capMs) / 86400000.0);
        s *= (1.0 + 0.2 / (1.0 + ageDays / 7.0));
        scored.add((row: row, score: s));
      }

      if (scored.isEmpty) return const [];
      scored.sort((a, b) => b.score.compareTo(a.score));
      final topHits = scored.take(topK).toList();

      final byId = <String, ZaloMessage>{};
      for (final hit in topHits) {
        final msg = _rowToMessage(hit.row);
        byId[msg.id] = msg;

        if (neighborWindow > 0) {
          final ts = (hit.row['captured_at'] as num?)?.toInt() ?? 0;
          final beforeRows = await db.query(
            'messages',
            where: 'target_key = ? AND captured_at < ?',
            whereArgs: [targetKey, ts],
            orderBy: 'captured_at DESC',
            limit: neighborWindow,
          );
          final afterRows = await db.query(
            'messages',
            where: 'target_key = ? AND captured_at > ?',
            whereArgs: [targetKey, ts],
            orderBy: 'captured_at ASC',
            limit: neighborWindow,
          );
          for (final nr in [...beforeRows, ...afterRows]) {
            final nm = _rowToMessage(nr);
            if (!excludeIds.contains(nm.id)) {
              byId[nm.id] = nm;
            }
          }
        }
      }

      final result = byId.values.toList()
        ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      return result;
    } catch (_) {
      return const [];
    }
  }

  ZaloMessage _rowToMessage(Map<String, Object?> row) {
    final attRaw = row['attachments_json'] as String? ?? '[]';
    var atts = <ZaloAttachment>[];
    try {
      final decoded = jsonDecode(attRaw);
      if (decoded is List) {
        atts = decoded
            .whereType<Map<String, dynamic>>()
            .map(ZaloAttachment.fromJson)
            .toList();
      }
    } catch (_) {}
    final ts = (row['captured_at'] as num?)?.toInt() ?? 0;
    return ZaloMessage(
      id: row['msg_id'] as String? ?? '',
      targetName: row['target_name'] as String? ?? '',
      sender: row['sender'] as String? ?? 'Không rõ',
      senderRole: row['sender_role'] as String? ?? '',
      text: row['text'] as String? ?? '',
      timeLabel: row['time_label'] as String? ?? '',
      isSelf: ((row['is_self'] as num?)?.toInt() ?? 0) == 1,
      capturedAt: DateTime.fromMillisecondsSinceEpoch(ts),
      attachments: atts,
    );
  }

  Future<void> deleteTargetData(String targetName) async {
    final db = _db;
    if (db == null) return;
    final tKey = targetName.trim().toLowerCase();
    if (tKey.isEmpty) return;
    try {
      await db.delete('messages', where: 'target_key = ?', whereArgs: [tKey]);
      await db.delete('session_summaries', where: 'target_key = ?', whereArgs: [tKey]);
      if (_ftsEnabled) {
        await db.delete('messages_fts', where: 'target_key = ?', whereArgs: [tKey]);
      }
    } catch (_) {}
  }

  Future<void> clearAllMessagesAndSummaries() async {
    final db = _db;
    if (db == null) return;
    try {
      await db.delete('messages');
      await db.delete('session_summaries');
      if (_ftsEnabled) {
        await db.delete('messages_fts');
      }
    } catch (_) {}
  }
}
