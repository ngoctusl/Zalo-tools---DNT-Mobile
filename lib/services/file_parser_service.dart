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

  const ParsedFilePayload({
    required this.fileName,
    required this.mimeType,
    this.extractedText,
    this.binaryBytes,
    this.isMultimodalSupported = false,
  });
}

class FileParserService {
  static String inferMimeType(String fileName, [String fallback = '']) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.txt') || lower.endsWith('.md') || lower.endsWith('.log')) {
      return 'text/plain';
    }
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
        lower.endsWith('.md') ||
        lower.endsWith('.json') ||
        lower.endsWith('.log') ||
        lower.endsWith('.xml')) {
      final text = utf8.decode(bytes, allowMalformed: true);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: _truncate(text, 25000),
      );
    }

    if (lower.endsWith('.docx')) {
      final text = _extractDocxText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, 25000)
            : 'Không trích xuất được văn bản từ file DOCX.',
      );
    }

    if (lower.endsWith('.xlsx')) {
      final text = _extractXlsxText(bytes);
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        extractedText: text.isNotEmpty
            ? _truncate(text, 25000)
            : 'Không trích xuất được dữ liệu bảng từ file XLSX.',
      );
    }

    if (lower.endsWith('.pdf') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp')) {
      return ParsedFilePayload(
        fileName: fileName,
        mimeType: mime,
        binaryBytes: bytes,
        isMultimodalSupported: true,
      );
    }

    return ParsedFilePayload(
      fileName: fileName,
      mimeType: mime,
      extractedText:
          'File nhị phân ($fileName, ${bytes.length} bytes). Hỗ trợ tốt nhất: PDF, DOCX, XLSX, TXT, CSV, PNG, JPG.',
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
      final buffer = StringBuffer();
      for (final para in document.findAllElements('w:p')) {
        final texts = para
            .findAllElements('w:t')
            .map((node) => node.innerText)
            .join();
        if (texts.trim().isNotEmpty) {
          buffer.writeln(texts.trim());
        }
      }
      return buffer.toString();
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

      final buffer = StringBuffer();
      final sheetFiles = archive.files
          .where((f) =>
              f.name.startsWith('xl/worksheets/sheet') &&
              f.name.endsWith('.xml'))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      for (final sheet in sheetFiles) {
        buffer.writeln('--- ${sheet.name.split('/').last} ---');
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
                  c.findAllElements('t').map((e) => e.innerText).join();
              if (inlineStr.isNotEmpty) cells.add(inlineStr);
              continue;
            }
            final rawVal = vNode.innerText;
            if (type == 's') {
              final idx = int.tryParse(rawVal);
              if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                cells.add(sharedStrings[idx]);
              }
            } else {
              cells.add(rawVal);
            }
          }
          if (cells.isNotEmpty) {
            buffer.writeln(cells.join(' | '));
          }
        }
      }
      return buffer.toString();
    } catch (_) {
      return '';
    }
  }

  static String _truncate(String input, int maxChars) {
    if (input.length <= maxChars) return input;
    return '${input.substring(0, maxChars)}\n... [Đã cắt bớt do quá dài]';
  }
}
