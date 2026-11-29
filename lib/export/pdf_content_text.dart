import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class PdfTextRun {
  const PdfTextRun({required this.x, required this.y, required this.text});

  final double x;
  final double y;
  final String text;
}

class PdfTextLine {
  const PdfTextLine({required this.y, required this.runs, required this.text});

  final double y;
  final List<PdfTextRun> runs;
  final String text;
}

/// Pulls visible text from typical `package:pdf` files (Flate content streams).
List<PdfTextRun> extractPdfTextRuns(Uint8List bytes) {
  final runs = <PdfTextRun>[];
  for (final stream in _decodeContentStreams(bytes)) {
    runs.addAll(_parseContent(stream));
  }
  return runs;
}

/// Painting-order text, page by page. Letterheads on page 2+ are stripped so
/// table rows that wrap across pages stay in reading sequence.
String extractPdfReadingText(Uint8List bytes) {
  final pages = <String>[];
  for (final stream in _decodeContentStreams(bytes)) {
    final runs = _parseContent(stream);
    if (runs.isEmpty) continue;
    pages.add(runs.map((run) => run.text).join(' '));
  }
  if (pages.isEmpty) return '';
  final buffer = StringBuffer(pages.first);
  final letterhead = RegExp(
    r'^INTERIOR\s+ESTIMATE\s+CLIENT:.*?Page\s+\d+\s+of\s+\d+\s*',
    caseSensitive: false,
  );
  for (var i = 1; i < pages.length; i++) {
    buffer.write(' ');
    buffer.write(pages[i].replaceFirst(letterhead, ''));
  }
  return buffer.toString().replaceAll(RegExp(r'[ \t]+'), ' ').trim();
}

List<PdfTextLine> clusterPdfTextLines(List<PdfTextRun> runs, {double tolerance = 2.4}) {
  if (runs.isEmpty) return const [];
  final sorted = [...runs]..sort((a, b) {
      final byY = b.y.compareTo(a.y);
      if (byY != 0) return byY;
      return a.x.compareTo(b.x);
    });
  final lines = <PdfTextLine>[];
  var bucket = <PdfTextRun>[sorted.first];
  var y = sorted.first.y;
  for (var i = 1; i < sorted.length; i++) {
    final run = sorted[i];
    if ((run.y - y).abs() <= tolerance) {
      bucket.add(run);
      continue;
    }
    lines.add(_lineFrom(bucket, y));
    bucket = [run];
    y = run.y;
  }
  lines.add(_lineFrom(bucket, y));
  return lines;
}

String extractPdfPlainText(Uint8List bytes) => extractPdfReadingText(bytes);

PdfTextLine _lineFrom(List<PdfTextRun> bucket, double y) {
  bucket.sort((a, b) => a.x.compareTo(b.x));
  return PdfTextLine(y: y, runs: List.unmodifiable(bucket), text: bucket.map((run) => run.text).join(' ').trim());
}

List<String> _decodeContentStreams(Uint8List bytes) {
  final decoded = <String>[];
  var i = 0;
  while (i < bytes.length) {
    final start = _indexOfAscii(bytes, 'stream', i);
    if (start < 0) break;
    if (!_isKeyword(bytes, start, 'stream'.length)) {
      i = start + 6;
      continue;
    }
    var dataStart = start + 6;
    if (dataStart < bytes.length && bytes[dataStart] == 13) dataStart += 1;
    if (dataStart < bytes.length && bytes[dataStart] == 10) dataStart += 1;
    final end = _indexOfAscii(bytes, 'endstream', dataStart);
    if (end < 0) break;
    final dictStart = _lastBeginDict(bytes, start);
    final dict = dictStart >= 0 ? latin1.decode(bytes.sublist(dictStart, start), allowInvalid: true) : '';
    var payload = bytes.sublist(dataStart, end);
    while (payload.isNotEmpty && (payload.last == 10 || payload.last == 13 || payload.last == 32)) {
      payload = payload.sublist(0, payload.length - 1);
    }
    final inflated = _maybeInflate(dict, payload);
    if (_looksLikeTextContent(inflated)) {
      decoded.add(inflated);
    }
    i = end + 9;
  }
  return decoded;
}

String _maybeInflate(String dict, Uint8List payload) {
  final usesFlate = dict.contains('/FlateDecode');
  if (usesFlate || _looksZlib(payload)) {
    try {
      return latin1.decode(Uint8List.fromList(ZLibDecoder().decodeBytes(payload)), allowInvalid: true);
    } catch (_) {}
    try {
      return latin1.decode(Uint8List.fromList(Inflate(payload).getBytes()), allowInvalid: true);
    } catch (_) {}
  }
  return latin1.decode(payload, allowInvalid: true);
}

bool _looksZlib(Uint8List payload) {
  return payload.length > 2 && payload[0] == 0x78 && (payload[1] == 0x01 || payload[1] == 0x9c || payload[1] == 0xda);
}

bool _looksLikeTextContent(String inflated) {
  if (inflated.length > 400000) return false;
  if (!inflated.contains('BT')) return false;
  if (!inflated.contains('TJ') && !inflated.contains('Tj') && !inflated.contains(" '")) return false;
  final n = inflated.length < 2500 ? inflated.length : 2500;
  var printable = 0;
  for (var i = 0; i < n; i++) {
    final c = inflated.codeUnitAt(i);
    if (c == 9 || c == 10 || c == 13 || (c >= 32 && c < 127)) printable++;
  }
  return printable / n > 0.55;
}

List<PdfTextRun> _parseContent(String content) {
  final tokens = _tokenize(content);
  final runs = <PdfTextRun>[];
  var x = 0.0;
  var y = 0.0;
  final stack = <Object?>[];
  var inArray = false;
  var arrayItems = <Object?>[];

  void flushOperator(String op) {
    switch (op) {
      case 'BT':
        x = 0;
        y = 0;
      case 'Tm':
        if (stack.length >= 6) {
          x = _asDouble(stack[stack.length - 2]);
          y = _asDouble(stack[stack.length - 1]);
        }
      case 'Td':
      case 'TD':
        if (stack.length >= 2) {
          x += _asDouble(stack[stack.length - 2]);
          y += _asDouble(stack[stack.length - 1]);
        }
      case 'Tj':
        final text = stack.isNotEmpty && stack.last is String ? stack.last as String : null;
        if (text != null && text.trim().isNotEmpty) {
          runs.add(PdfTextRun(x: x, y: y, text: text));
        }
      case "'":
        if (stack.isNotEmpty && stack.last is String) {
          final text = stack.last as String;
          if (text.trim().isNotEmpty) {
            runs.add(PdfTextRun(x: x, y: y, text: text));
          }
        }
      case 'TJ':
        final items = arrayItems;
        final buffer = StringBuffer();
        for (final item in items) {
          if (item is String) buffer.write(item);
        }
        final text = buffer.toString();
        if (text.trim().isNotEmpty) {
          runs.add(PdfTextRun(x: x, y: y, text: text));
        }
    }
    stack.clear();
    arrayItems = [];
    inArray = false;
  }

  for (final token in tokens) {
    if (token is _PdfOp) {
      flushOperator(token.name);
      continue;
    }
    if (token == '[') {
      inArray = true;
      arrayItems = [];
      continue;
    }
    if (token == ']') {
      inArray = false;
      stack.add(arrayItems);
      continue;
    }
    if (inArray) {
      arrayItems.add(token);
    } else if (token is num || token is String) {
      stack.add(token);
    }
  }
  return runs;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

class _PdfOp {
  const _PdfOp(this.name);
  final String name;
}

List<Object?> _tokenize(String content) {
  final tokens = <Object?>[];
  var i = 0;
  while (i < content.length) {
    final ch = content.codeUnitAt(i);
    if (ch == 37) {
      while (i < content.length && content.codeUnitAt(i) != 10 && content.codeUnitAt(i) != 13) {
        i++;
      }
      continue;
    }
    if (ch <= 32) {
      i++;
      continue;
    }
    if (ch == 91) {
      tokens.add('[');
      i++;
      continue;
    }
    if (ch == 93) {
      tokens.add(']');
      i++;
      continue;
    }
    if (ch == 40) {
      final parsed = _readLiteral(content, i);
      tokens.add(parsed.$1);
      i = parsed.$2;
      continue;
    }
    if (ch == 60 && i + 1 < content.length && content.codeUnitAt(i + 1) != 60) {
      final parsed = _readHex(content, i);
      tokens.add(parsed.$1);
      i = parsed.$2;
      continue;
    }
    if (ch == 47) {
      i++;
      while (i < content.length && !_isDelim(content.codeUnitAt(i))) {
        i++;
      }
      continue;
    }
    if (ch == 43 || ch == 45 || ch == 46 || (ch >= 48 && ch <= 57)) {
      final start = i;
      i++;
      while (i < content.length) {
        final next = content.codeUnitAt(i);
        if ((next >= 48 && next <= 57) || next == 46 || next == 43 || next == 45 || next == 101 || next == 69) {
          i++;
        } else {
          break;
        }
      }
      tokens.add(num.tryParse(content.substring(start, i)) ?? 0);
      continue;
    }
    if (ch == 39 || ch == 34) {
      tokens.add(_PdfOp(String.fromCharCode(ch)));
      i++;
      continue;
    }
    if ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122)) {
      final start = i;
      i++;
      while (i < content.length) {
        final next = content.codeUnitAt(i);
        if ((next >= 65 && next <= 90) || (next >= 97 && next <= 122) || (next >= 48 && next <= 57) || next == 42) {
          i++;
        } else {
          break;
        }
      }
      tokens.add(_PdfOp(content.substring(start, i)));
      continue;
    }
    i++;
  }
  return tokens;
}

(String, int) _readLiteral(String content, int start) {
  final buffer = StringBuffer();
  var i = start + 1;
  var depth = 1;
  while (i < content.length) {
    final ch = content.codeUnitAt(i);
    if (ch == 92 && i + 1 < content.length) {
      i++;
      final esc = content.codeUnitAt(i);
      switch (esc) {
        case 110:
          buffer.write('\n');
        case 114:
          buffer.write('\r');
        case 116:
          buffer.write('\t');
        case 98:
          buffer.write('\b');
        case 102:
          buffer.write('\f');
        case 40:
        case 41:
        case 92:
          buffer.write(String.fromCharCode(esc));
        default:
          if (esc >= 48 && esc <= 57) {
            var oct = String.fromCharCode(esc);
            var count = 1;
            while (count < 3 && i + 1 < content.length) {
              final next = content.codeUnitAt(i + 1);
              if (next < 48 || next > 55) break;
              i++;
              oct += String.fromCharCode(next);
              count++;
            }
            buffer.writeCharCode(int.parse(oct, radix: 8));
          }
      }
      i++;
      continue;
    }
    if (ch == 40) {
      depth++;
      buffer.write('(');
      i++;
      continue;
    }
    if (ch == 41) {
      depth--;
      if (depth == 0) {
        return (buffer.toString(), i + 1);
      }
      buffer.write(')');
      i++;
      continue;
    }
    buffer.write(String.fromCharCode(ch));
    i++;
  }
  return (buffer.toString(), i);
}

(String, int) _readHex(String content, int start) {
  var i = start + 1;
  final hex = StringBuffer();
  while (i < content.length && content.codeUnitAt(i) != 62) {
    final ch = content.codeUnitAt(i);
    if ((ch >= 48 && ch <= 57) || (ch >= 65 && ch <= 70) || (ch >= 97 && ch <= 102)) {
      hex.write(String.fromCharCode(ch));
    }
    i++;
  }
  var digits = hex.toString();
  if (digits.length.isOdd) digits += '0';
  final out = StringBuffer();
  for (var n = 0; n < digits.length; n += 2) {
    out.writeCharCode(int.parse(digits.substring(n, n + 2), radix: 16));
  }
  return (out.toString(), i < content.length ? i + 1 : i);
}

bool _isDelim(int ch) {
  return ch <= 32 ||
      ch == 40 ||
      ch == 41 ||
      ch == 60 ||
      ch == 62 ||
      ch == 91 ||
      ch == 93 ||
      ch == 123 ||
      ch == 125 ||
      ch == 47 ||
      ch == 37;
}

int _indexOfAscii(Uint8List bytes, String needle, int start) {
  final first = needle.codeUnitAt(0);
  final n = needle.length;
  for (var i = start; i <= bytes.length - n; i++) {
    if (bytes[i] != first) continue;
    var ok = true;
    for (var k = 1; k < n; k++) {
      if (bytes[i + k] != needle.codeUnitAt(k)) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}

bool _isKeyword(Uint8List bytes, int start, int length) {
  final before = start == 0 ? 32 : bytes[start - 1];
  final after = start + length >= bytes.length ? 32 : bytes[start + length];
  return _isDelim(before) && _isDelim(after);
}

int _lastBeginDict(Uint8List bytes, int from) {
  for (var i = from - 2; i >= 0; i--) {
    if (bytes[i] == 60 && bytes[i + 1] == 60) return i;
  }
  return -1;
}
