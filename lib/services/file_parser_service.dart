import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class ParsedFilePayload {
  final String fileName;
  final String mimeType;
  final String? extractedText;
  final Uint8List? binaryBytes;
  final bool isMultimodalSupported;
  final bool isInvalidImageData;

  const ParsedFilePayload({
    required this.fileName,
    required this.mimeType,
    this.extractedText,
    this.binaryBytes,
    this.isMultimodalSupported = false,
    this.isInvalidImageData = false,
  });
}

class FileParserService {
  static const int maxExtractedChars = 80000;

  static bool isSupportedMultimodalMime(String mime) {
    return mime == 'image/jpeg' ||
        mime == 'image/png' ||
        mime == 'image/webp' ||
        mime == 'application/pdf';
  }

  static bool isValidMultimodalImageOrPdf(Uint8List bytes) {
    if (bytes.length < 64) return false;
    final m = detectMimeFromMagicBytes(bytes);
    return m != null && isSupportedMultimodalMime(m);
  }

  static String? detectMimeFromMagicBytes(Uint8List bytes) {
    if (bytes.length < 12) return null;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }
    // WebP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    // PDF: %PDF-
    if (bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D) {
      return 'application/pdf';
    }
    // GIF: GIF87a / GIF89a
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return 'image/gif';
    }
    // MP4 / HEIC ISO BMFF: ....ftyp
    if (bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      return 'video/mp4';
    }
    // HTML / XML / JSON text
    final head = utf8
        .decode(bytes.sublist(0, bytes.length > 64 ? 64 : bytes.length),
            allowMalformed: true)
        .trimLeft()
        .toLowerCase();
    if (head.startsWith('<!doctype') ||
        head.startsWith('<html') ||
        head.startsWith('<head') ||
        head.startsWith('<svg') ||
        head.startsWith('<?xml')) {
      return 'text/html';
    }
    if (head.startsWith('{') || head.startsWith('[')) {
      return 'application/json';
    }
    return null;
  }

  static String inferMimeType(String fileName, [String fallback = '']) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lower.endsWith('.doc')) return 'application/msword';
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lower.endsWith('.xls')) return 'application/vnd.ms-excel';
    if (lower.endsWith('.pptx')) {
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    }
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.tsv')) return 'text/tab-separated-values';
    if (lower.endsWith('.txt') || lower.endsWith('.md') || lower.endsWith('.log')) {
      return 'text/plain';
    }
    if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
    if (lower.endsWith('.rtf')) return 'application/rtf';
    if (lower.endsWith('.json')) return 'application/json';
    return fallback.isNotEmpty ? fallback : 'application/octet-stream';
  }

  static ParsedFilePayload parseBytes(
    String fileName,
    Uint8List bytes, {
    String? mimeHint,
  }) {
    final lower = fileName.toLowerCase();
    final mime = inferMimeType(fileName, mimeHint ?? '');

    if (lower.endsWith('.txt') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.tsv') ||
        lower.endsWith('.md') ||
        lower.endsWith('.json') ||
        lower.endsWith('.log') ||
        lower.endsWith('.xml') ||
        lower.endsWith('.yaml') ||
        lower.endsWith('.yml')) {
      final text = utf8.decode(bytes, allowMalformed: true);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: _truncate(text.trim(), maxExtractedChars),
      );
    }

    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      final raw = utf8.decode(bytes, allowMalformed: true);
      final text = _extractHtmlText(raw);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: _truncate(text, maxExtractedChars),
      );
    }

    if (lower.endsWith('.rtf')) {
      final raw = latin1.decode(bytes, allowInvalid: true);
      final text = _extractRtfText(raw);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: _truncate(text, maxExtractedChars),
      );
    }

    if (lower.endsWith('.docx')) {
      final text = _extractDocxText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, maxExtractedChars)
            : 'Không trích xuất được văn bản từ file DOCX.',
      );
    }

    if (lower.endsWith('.xlsx')) {
      final text = _extractXlsxText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, maxExtractedChars)
            : 'Không trích xuất được dữ liệu bảng từ file XLSX.',
      );
    }

    if (lower.endsWith('.pptx')) {
      final text = _extractPptxText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, maxExtractedChars)
            : 'Không trích xuất được nội dung từ file PPTX.',
      );
    }

    if (lower.endsWith('.doc') || lower.endsWith('.xls')) {
      final text = _extractLegacyOfficeText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, maxExtractedChars)
            : 'File định dạng Office cũ ($fileName). Hãy lưu lại dưới dạng .docx / .xlsx / .pdf để AI đọc chính xác 100%.',
      );
    }

    if (lower.endsWith('.pdf') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      final detectedMime = detectMimeFromMagicBytes(bytes);
      if (detectedMime != null && isSupportedMultimodalMime(detectedMime) && bytes.length >= 64) {
        return ParsedFilePayload(
          fileName: fileName,
          mimeType: detectedMime,
          binaryBytes: bytes,
          isMultimodalSupported: true,
        );
      }
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: detectedMime ?? mime,
        extractedText: '',
        isMultimodalSupported: false,
        isInvalidImageData: true,
      );
    }

    // Fallback: thử giải mã nếu là file văn bản không có đuôi chuẩn
    final maybeText = _tryDecodePlainText(bytes);
    if (maybeText.isNotEmpty) {
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: 'text/plain',
        extractedText: _truncate(maybeText, maxExtractedChars),
      );
    }

    return ParsedFilePayload(
      fileName: fileName,
      mimeType: mime,
      extractedText:
          'File nhị phân ($fileName, ${bytes.length} bytes). Hỗ trợ tốt nhất: PDF, DOCX, XLSX, PPTX, CSV, TXT, JSON, HTML, ảnh chụp.',
    );
  }

  static String _extractDocxText(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final docFile = archive.findFile('word/document.xml');
      if (docFile == null) return '';
      final xmlString = utf8.decode(
        docFile.content as List<int>,
        allowMalformed: true,
      );
      final document = XmlDocument.parse(xmlString);
      final body = document.findAllElements('w:body').firstOrNull;
      final buffer = StringBuffer();

      if (body != null) {
        for (final node in body.childElements) {
          final tag = node.name.qualified;
          if (tag == 'w:p') {
            final line = node
                .findAllElements('w:t')
                .map((t) => t.innerText)
                .join()
                .trim();
            if (line.isNotEmpty) buffer.writeln(line);
          } else if (tag == 'w:tbl') {
            for (final row in node.findAllElements('w:tr')) {
              final cells = <String>[];
              for (final cell in row.findAllElements('w:tc')) {
                final cellText = cell
                    .findAllElements('w:p')
                    .map((p) => p
                        .findAllElements('w:t')
                        .map((t) => t.innerText)
                        .join()
                        .trim())
                    .where((t) => t.isNotEmpty)
                    .join(' ');
                if (cellText.isNotEmpty) cells.add(cellText);
              }
              if (cells.isNotEmpty) {
                buffer.writeln(cells.join(' | '));
              }
            }
          }
        }
      } else {
        for (final para in document.findAllElements('w:p')) {
          final texts = para
              .findAllElements('w:t')
              .map((node) => node.innerText)
              .join()
              .trim();
          if (texts.isNotEmpty) buffer.writeln(texts);
        }
      }
      return buffer.toString().trim();
    } catch (_) {
      return '';
    }
  }

  static String _extractXlsxText(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final sharedStrings = <String>[];
      final sharedFile = archive.findFile('xl/sharedStrings.xml');
      if (sharedFile != null) {
        final ssXml = utf8.decode(
          sharedFile.content as List<int>,
          allowMalformed: true,
        );
        final ssDoc = XmlDocument.parse(ssXml);
        for (final si in ssDoc.findAllElements('si')) {
          final t = si.findAllElements('t').map((e) => e.innerText).join();
          sharedStrings.add(t);
        }
      }

      // Đọc tên thật của từng sheet từ xl/workbook.xml
      final sheetNames = <String>[];
      final wbFile = archive.findFile('xl/workbook.xml');
      if (wbFile != null) {
        try {
          final wbXml = utf8.decode(
            wbFile.content as List<int>,
            allowMalformed: true,
          );
          final wbDoc = XmlDocument.parse(wbXml);
          for (final sh in wbDoc.findAllElements('sheet')) {
            final n = sh.getAttribute('name')?.trim() ?? '';
            if (n.isNotEmpty) sheetNames.add(n);
          }
        } catch (_) {}
      }

      final buffer = StringBuffer();
      final sheetFiles = archive.files
          .where((f) =>
              f.name.startsWith('xl/worksheets/sheet') &&
              f.name.endsWith('.xml'))
          .toList()
        ..sort((a, b) {
          final na = int.tryParse(
                  RegExp(r'sheet(\d+)\.xml').firstMatch(a.name)?.group(1) ??
                      '') ??
              0;
          final nb = int.tryParse(
                  RegExp(r'sheet(\d+)\.xml').firstMatch(b.name)?.group(1) ??
                      '') ??
              0;
          return na.compareTo(nb);
        });

      for (var sIdx = 0; sIdx < sheetFiles.length; sIdx++) {
        final sheet = sheetFiles[sIdx];
        final displayName = sIdx < sheetNames.length
            ? sheetNames[sIdx]
            : sheet.name.split('/').last;
        buffer.writeln('=== Sheet: $displayName ===');
        final xmlStr = utf8.decode(
          sheet.content as List<int>,
          allowMalformed: true,
        );
        final doc = XmlDocument.parse(xmlStr);
        for (final row in doc.findAllElements('row')) {
          final cells = <String>[];
          for (final c in row.findAllElements('c')) {
            final type = c.getAttribute('t');
            final vNode = c.findElements('v').firstOrNull;
            if (vNode == null) {
              final inlineStr =
                  c.findAllElements('t').map((e) => e.innerText).join().trim();
              if (inlineStr.isNotEmpty) cells.add(inlineStr);
              continue;
            }
            final rawVal = vNode.innerText.trim();
            if (rawVal.isEmpty) continue;
            if (type == 's') {
              final idx = int.tryParse(rawVal);
              if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                final val = sharedStrings[idx].replaceAll(RegExp(r'\s+'), ' ').trim();
                if (val.isNotEmpty) cells.add(val);
              }
            } else if (type == 'b') {
              cells.add(rawVal == '1' ? 'TRUE' : 'FALSE');
            } else {
              cells.add(rawVal);
            }
          }
          if (cells.isNotEmpty) {
            buffer.writeln(cells.join(' | '));
          }
        }
      }
      return buffer.toString().trim();
    } catch (_) {
      return '';
    }
  }

  static String _extractPptxText(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final slides = archive.files
          .where((f) =>
              f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
          .toList()
        ..sort((a, b) {
          final na = int.tryParse(
                  RegExp(r'slide(\d+)\.xml').firstMatch(a.name)?.group(1) ??
                      '') ??
              0;
          final nb = int.tryParse(
                  RegExp(r'slide(\d+)\.xml').firstMatch(b.name)?.group(1) ??
                      '') ??
              0;
          return na.compareTo(nb);
        });
      final buffer = StringBuffer();
      for (var i = 0; i < slides.length; i++) {
        final xmlStr = utf8.decode(
          slides[i].content as List<int>,
          allowMalformed: true,
        );
        final doc = XmlDocument.parse(xmlStr);
        final texts = doc
            .findAllElements('a:t')
            .map((e) => e.innerText.trim())
            .where((t) => t.isNotEmpty)
            .toList();
        if (texts.isNotEmpty) {
          buffer.writeln('--- Slide ${i + 1} ---');
          buffer.writeln(texts.join(' '));
        }
      }
      return buffer.toString().trim();
    } catch (_) {
      return '';
    }
  }

  static String _extractHtmlText(String html) {
    var cleaned = html
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<(br|p|div|tr|li|h[1-6])[^>]*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<td[^>]*>', caseSensitive: false), ' | ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"');
    final lines = cleaned
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return lines.join('\n');
  }

  static String _extractRtfText(String rtf) {
    final cleaned = rtf
        .replaceAll(RegExp(r'\\par\b'), '\n')
        .replaceAll(RegExp(r'\\[a-zA-Z]+\-?\d* ?'), '')
        .replaceAll(RegExp(r'[{}]'), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return cleaned;
  }

  static String _extractLegacyOfficeText(Uint8List bytes) {
    // Trích xuất chuỗi UTF-16LE (chuẩn văn bản tiếng Việt trong .doc/.xls cũ)
    final out = StringBuffer();
    final run = StringBuffer();
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final code = bytes[i] | (bytes[i + 1] << 8);
      final isPrintable = (code >= 0x20 && code <= 0x7E) ||
          (code >= 0x00C0 && code <= 0x024F) ||
          (code >= 0x1E00 && code <= 0x1EFF) ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x09;
      if (isPrintable) {
        run.writeCharCode(code);
      } else {
        final s = run.toString().trim();
        if (s.length >= 4) {
          out.writeln(s);
        }
        run.clear();
      }
      if (out.length > maxExtractedChars) break;
    }
    final tail = run.toString().trim();
    if (tail.length >= 4) out.writeln(tail);
    return out.toString().trim();
  }

  static String _tryDecodePlainText(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 2 * 1024 * 1024) return '';
    var printable = 0;
    final sampleLen = bytes.length > 2048 ? 2048 : bytes.length;
    for (var i = 0; i < sampleLen; i++) {
      final b = bytes[i];
      if (b == 9 || b == 10 || b == 13 || (b >= 32 && b <= 126) || b >= 128) {
        printable++;
      }
    }
    if (printable / sampleLen < 0.9) return '';
    return utf8.decode(bytes, allowMalformed: true).trim();
  }

  static String _truncate(String input, int maxChars) {
    if (input.length <= maxChars) return input;
    return '${input.substring(0, maxChars)}\n... [Đã cắt bớt do quá dài]';
  }
}
