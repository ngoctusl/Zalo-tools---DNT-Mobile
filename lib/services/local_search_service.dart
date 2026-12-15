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
    'em', 'anh', 'chi', 'minh', 'ban', 'toi', 'chau', 'chu', 'co', 'bac',
    'oi', 'a', 'nhe', 'nha', 'nhi', 'di', 'len', 'xuong', 'ra', 'vao',
    'tu', 'den', 'tai', 'o', 'tren', 'duoi', 'trong', 'ngoai', 've',
    'nao', 'gi', 'sao', 'the', 'vay', 'nhu', 'de', 'ma', 'neu', 'vi',
    'nen', 'hay', 'hoac', 'nhung', 'con', 'cung', 'chi', 'moi', 'rat',
    'qua', 'lam', 'xem', 'hoi', 'noi', 'biet', 'chua', 'het', 'luon',
    'ok', 'oke', 'okay', 'vang', 'da', 'uh', 'uk', 'cam', 'on',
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
        r'\b(hop|lich|hen|han|nop|bao cao|cong van|van ban|ke hoach|quyet dinh|thong bao|tai lieu|file|pdf|docx|xlsx|diem|thi|kiem tra|ngay mai|thu [2-7]|chu nhat|\d{1,2}h|\d{1,2}:\d{2}|\d{1,2}/\d{1,2})\b',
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
          LIMIT 30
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
}
