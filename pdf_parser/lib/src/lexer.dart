import 'dart:typed_data';

import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/objects.dart';

/// Result of parsing an indirect object (`N G obj ... endobj`).
class IndirectObject {
  final int number;
  final int generation;
  final Object? value;

  const IndirectObject(this.number, this.generation, this.value);
}

/// Low-level PDF tokenizer and object parser.
///
/// The lexer operates directly on a [Uint8List] and keeps an index [pos].
/// It is used both for parsing file objects (with [allowRefs] enabled) and for
/// parsing content streams (with [allowRefs] disabled).
class PdfLexer {
  final Uint8List bytes;
  int pos;
  final bool allowRefs;

  PdfLexer(this.bytes, {this.pos = 0, this.allowRefs = true});

  static bool isWhitespace(int c) =>
      c == 0x00 ||
      c == 0x09 ||
      c == 0x0A ||
      c == 0x0C ||
      c == 0x0D ||
      c == 0x20;

  static bool isDelimiter(int c) =>
      c == 0x28 || // (
      c == 0x29 || // )
      c == 0x3C || // <
      c == 0x3E || // >
      c == 0x5B || // [
      c == 0x5D || // ]
      c == 0x7B || // {
      c == 0x7D || // }
      c == 0x2F || // /
      c == 0x25 || // %
      isWhitespace(c);

  bool get isAtEnd => pos >= bytes.length;

  int peekByte([int offset = 0]) {
    final i = pos + offset;
    return i < bytes.length ? bytes[i] : -1;
  }

  int readByte() => pos < bytes.length ? bytes[pos++] : -1;

  /// Skips whitespace and `%` comments.
  void skipWhitespace() {
    while (pos < bytes.length) {
      final c = bytes[pos];
      if (isWhitespace(c)) {
        pos++;
      } else if (c == 0x25) {
        // Comment until end of line.
        pos++;
        while (pos < bytes.length) {
          final cc = bytes[pos];
          if (cc == 0x0A || cc == 0x0D) break;
          pos++;
        }
      } else {
        break;
      }
    }
  }

  bool matchesKeyword(String keyword) {
    final len = keyword.length;
    if (pos + len > bytes.length) return false;
    for (var i = 0; i < len; i++) {
      if (bytes[pos + i] != keyword.codeUnitAt(i)) return false;
    }
    if (pos + len < bytes.length) {
      final next = bytes[pos + len];
      if (!isDelimiter(next)) return false;
    }
    return true;
  }

  void expectKeyword(String keyword) {
    skipWhitespace();
    if (!matchesKeyword(keyword)) {
      throw PdfFormatException('Expected "$keyword"', pos);
    }
    pos += keyword.length;
  }

  /// Parses a PDF name. The current byte must be `/`.
  String parseName() {
    if (peekByte() != 0x2F) {
      throw PdfFormatException('Expected name', pos);
    }
    pos++;
    final start = pos;
    var hasEscape = false;
    while (pos < bytes.length) {
      final c = bytes[pos];
      if (isDelimiter(c)) break;
      if (c == 0x23) hasEscape = true; // #
      pos++;
    }
    if (!hasEscape) {
      return String.fromCharCodes(bytes, start, pos);
    }
    final out = <int>[];
    var i = start;
    while (i < pos) {
      final c = bytes[i];
      if (c == 0x23 && i + 2 < pos) {
        final hi = _hexValue(bytes[i + 1]);
        final lo = _hexValue(bytes[i + 2]);
        if (hi >= 0 && lo >= 0) {
          out.add((hi << 4) | lo);
          i += 3;
          continue;
        }
      }
      out.add(c);
      i++;
    }
    return String.fromCharCodes(out);
  }

  static int _hexValue(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    return -1;
  }

  /// Parses a literal string. The current byte must be `(`.
  PdfString parseLiteralString() {
    if (peekByte() != 0x28) {
      throw PdfFormatException('Expected literal string', pos);
    }
    pos++;
    final out = <int>[];
    var depth = 1;
    while (pos < bytes.length) {
      final c = bytes[pos++];
      if (c == 0x5C) {
        // Backslash escape.
        if (pos >= bytes.length) break;
        final e = bytes[pos++];
        switch (e) {
          case 0x6E: // n
            out.add(0x0A);
            break;
          case 0x72: // r
            out.add(0x0D);
            break;
          case 0x74: // t
            out.add(0x09);
            break;
          case 0x62: // b
            out.add(0x08);
            break;
          case 0x66: // f
            out.add(0x0C);
            break;
          case 0x28: // (
            out.add(0x28);
            break;
          case 0x29: // )
            out.add(0x29);
            break;
          case 0x5C: // \
            out.add(0x5C);
            break;
          case 0x0D:
            // Line continuation; swallow optional LF.
            if (pos < bytes.length && bytes[pos] == 0x0A) pos++;
            break;
          case 0x0A:
            // Line continuation.
            break;
          default:
            if (e >= 0x30 && e <= 0x37) {
              // Octal escape, up to 3 digits.
              var value = e - 0x30;
              for (var i = 0; i < 2 && pos < bytes.length; i++) {
                final d = bytes[pos];
                if (d < 0x30 || d > 0x37) break;
                value = (value << 3) | (d - 0x30);
                pos++;
              }
              out.add(value & 0xFF);
            } else {
              out.add(e);
            }
            break;
        }
      } else if (c == 0x28) {
        depth++;
        out.add(c);
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) break;
        out.add(c);
      } else if (c == 0x0D) {
        // Normalize CR / CRLF to LF.
        if (pos < bytes.length && bytes[pos] == 0x0A) pos++;
        out.add(0x0A);
      } else {
        out.add(c);
      }
    }
    return PdfString(Uint8List.fromList(out));
  }

  /// Parses a hex string. The current byte must be `<` (not `<<`).
  PdfString parseHexString() {
    if (peekByte() != 0x3C) {
      throw PdfFormatException('Expected hex string', pos);
    }
    pos++;
    final out = <int>[];
    var high = -1;
    while (pos < bytes.length) {
      final c = bytes[pos++];
      if (c == 0x3E) break; // >
      if (isWhitespace(c)) continue;
      final v = _hexValue(c);
      if (v < 0) continue;
      if (high < 0) {
        high = v;
      } else {
        out.add((high << 4) | v);
        high = -1;
      }
    }
    if (high >= 0) out.add(high << 4);
    return PdfString(Uint8List.fromList(out));
  }

  /// Parses an array. The current byte must be `[`.
  PdfArray parseArray() {
    if (peekByte() != 0x5B) {
      throw PdfFormatException('Expected array', pos);
    }
    pos++;
    final result = <Object?>[];
    while (true) {
      skipWhitespace();
      if (isAtEnd) break;
      if (peekByte() == 0x5D) {
        pos++;
        break;
      }
      final before = pos;
      result.add(parseValue());
      if (pos == before) pos++;
    }
    return result;
  }

  /// Parses a dictionary. The current bytes must be `<<`.
  PdfDict parseDict() {
    if (peekByte() != 0x3C || peekByte(1) != 0x3C) {
      throw PdfFormatException('Expected dictionary', pos);
    }
    pos += 2;
    final result = <String, Object?>{};
    while (true) {
      skipWhitespace();
      if (isAtEnd) break;
      if (peekByte() == 0x3E && peekByte(1) == 0x3E) {
        pos += 2;
        break;
      }
      if (peekByte() != 0x2F) {
        // Malformed key; skip a token to avoid an infinite loop.
        final before = pos;
        parseValue();
        if (pos == before) pos++;
        continue;
      }
      final key = parseName();
      skipWhitespace();
      final value = parseValue();
      result[key] = value;
    }
    return result;
  }

  /// Parses a number (integer or real).
  num parseNumber() {
    final start = pos;
    var c = peekByte();
    if (c == 0x2B || c == 0x2D) {
      pos++;
      c = peekByte();
    }
    var digits = 0;
    while (c >= 0x30 && c <= 0x39) {
      pos++;
      digits++;
      c = peekByte();
    }
    var hasDot = false;
    if (c == 0x2E) {
      hasDot = true;
      pos++;
      c = peekByte();
      while (c >= 0x30 && c <= 0x39) {
        pos++;
        digits++;
        c = peekByte();
      }
    }
    if (digits == 0) {
      pos = start;
      throw PdfFormatException('Invalid number', start);
    }
    var hasExponent = false;
    if (c == 0x65 || c == 0x45) {
      hasExponent = true;
      pos++;
      c = peekByte();
      if (c == 0x2B || c == 0x2D) {
        pos++;
        c = peekByte();
      }
      var expDigits = 0;
      while (c >= 0x30 && c <= 0x39) {
        pos++;
        expDigits++;
        c = peekByte();
      }
      if (expDigits == 0) {
        pos = start;
        throw PdfFormatException('Invalid number exponent', start);
      }
    }
    final text = String.fromCharCodes(bytes, start, pos);
    if (!hasDot && !hasExponent) {
      final i = int.tryParse(text);
      if (i != null) return i;
    }
    final d = double.tryParse(text);
    if (d == null) {
      throw PdfFormatException('Invalid number "$text"', start);
    }
    return d;
  }

  /// Parses a number, or an indirect reference if [allowRefs] is enabled.
  Object? parseNumberOrRef() {
    final first = parseNumber();
    if (!allowRefs || first is! int) return first;
    final save = pos;
    skipWhitespace();
    final c = peekByte();
    if (c >= 0x30 && c <= 0x39) {
      try {
        final second = parseNumber();
        if (second is int) {
          skipWhitespace();
          if (matchesKeyword('R')) {
            pos++;
            return PdfRef(first, second);
          }
        }
      } on PdfFormatException {
        // Not a reference; restore below.
      }
    }
    pos = save;
    return first;
  }

  /// Parses a bare keyword.
  String parseKeyword() {
    final start = pos;
    while (pos < bytes.length && !isDelimiter(bytes[pos])) {
      pos++;
    }
    if (pos == start) {
      // Unknown delimiter; consume one byte to guarantee progress.
      pos++;
      return String.fromCharCode(bytes[start]);
    }
    return String.fromCharCodes(bytes, start, pos);
  }

  /// Parses any PDF value.
  Object? parseValue() {
    skipWhitespace();
    if (isAtEnd) return null;
    final c = bytes[pos];
    switch (c) {
      case 0x2F: // /
        return parseName();
      case 0x28: // (
        return parseLiteralString();
      case 0x3C: // <
        if (peekByte(1) == 0x3C) return parseDict();
        return parseHexString();
      case 0x5B: // [
        return parseArray();
      case 0x5D: // ]
      case 0x3E: // >
        return null;
      case 0x74: // t
        if (matchesKeyword('true')) {
          pos += 4;
          return true;
        }
        return PdfKeyword(parseKeyword());
      case 0x66: // f
        if (matchesKeyword('false')) {
          pos += 5;
          return false;
        }
        return PdfKeyword(parseKeyword());
      case 0x6E: // n
        if (matchesKeyword('null')) {
          pos += 4;
          return null;
        }
        return PdfKeyword(parseKeyword());
      default:
        if ((c >= 0x30 && c <= 0x39) || c == 0x2B || c == 0x2D || c == 0x2E) {
          return parseNumberOrRef();
        }
        return PdfKeyword(parseKeyword());
    }
  }

  /// Parses an indirect object at the current position.
  ///
  /// [resolveLength] is used to resolve an indirect `/Length` entry for
  /// streams. If it returns null or throws, the stream end is found by
  /// scanning for `endstream`.
  IndirectObject parseIndirectObject({
    int? Function(PdfRef ref)? resolveLength,
  }) {
    skipWhitespace();
    final number = readInt();
    final generation = readInt();
    expectKeyword('obj');
    skipWhitespace();
    var value = parseValue();
    skipWhitespace();
    if (value is PdfDict && matchesKeyword('stream')) {
      pos += 6; // stream
      // Skip the EOL after "stream".
      if (pos < bytes.length) {
        if (bytes[pos] == 0x0D) {
          pos++;
          if (pos < bytes.length && bytes[pos] == 0x0A) pos++;
        } else if (bytes[pos] == 0x0A) {
          pos++;
        }
      }
      final dataStart = pos;
      int? length;
      final lengthObj = value['Length'];
      if (lengthObj is int) {
        length = lengthObj;
      } else if (lengthObj is PdfRef && resolveLength != null) {
        try {
          length = resolveLength(lengthObj);
        } catch (_) {
          length = null;
        }
      }
      Uint8List? data;
      if (length != null && length >= 0 && dataStart + length <= bytes.length) {
        final dataEnd = dataStart + length;
        var check = dataEnd;
        while (check < bytes.length && isWhitespace(bytes[check])) {
          check++;
        }
        if (_matchesAsciiAt('endstream', check)) {
          data = Uint8List.sublistView(bytes, dataStart, dataEnd);
          pos = dataEnd;
        }
      }
      if (data == null) {
        final end = _findEndstream(dataStart);
        if (end < 0) {
          data = Uint8List.sublistView(bytes, dataStart);
          pos = bytes.length;
        } else {
          var dataEnd = end;
          // Trim one EOL before "endstream".
          if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0A) {
            dataEnd--;
            if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) {
              dataEnd--;
            }
          } else if (dataEnd > dataStart && bytes[dataEnd - 1] == 0x0D) {
            dataEnd--;
          }
          data = Uint8List.sublistView(bytes, dataStart, dataEnd);
          pos = end;
        }
      }
      skipWhitespace();
      if (matchesKeyword('endstream')) {
        pos += 9;
      }
      value = PdfStream(value, data, objectNumber: number);
    }
    skipWhitespace();
    if (matchesKeyword('endobj')) {
      pos += 6;
    }
    return IndirectObject(number, generation, value);
  }

  /// Reads an integer, skipping leading whitespace.
  int readInt() {
    skipWhitespace();
    final value = parseNumber();
    if (value is int) return value;
    throw PdfFormatException('Expected integer', pos);
  }

  int _findEndstream(int start) {
    var searchFrom = start;
    while (true) {
      final idx = _indexOfAscii('endstream', searchFrom);
      if (idx < 0) return -1;
      var check = idx + 9;
      while (check < bytes.length && isWhitespace(bytes[check])) {
        check++;
      }
      if (check >= bytes.length || _matchesAsciiAt('endobj', check)) {
        return idx;
      }
      searchFrom = idx + 9;
    }
  }

  bool _matchesAsciiAt(String pattern, int offset) {
    if (offset + pattern.length > bytes.length) return false;
    for (var i = 0; i < pattern.length; i++) {
      if (bytes[offset + i] != pattern.codeUnitAt(i)) return false;
    }
    return true;
  }

  int _indexOfAscii(String pattern, int start) {
    final len = pattern.length;
    final first = pattern.codeUnitAt(0);
    final limit = bytes.length - len;
    for (var i = start; i <= limit; i++) {
      if (bytes[i] != first) continue;
      var match = true;
      for (var j = 1; j < len; j++) {
        if (bytes[i + j] != pattern.codeUnitAt(j)) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }
    return -1;
  }
}
