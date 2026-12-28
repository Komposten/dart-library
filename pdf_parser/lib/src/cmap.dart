import 'dart:typed_data';

import 'package:pdf_parser/src/lexer.dart';
import 'package:pdf_parser/src/objects.dart';

class _CodeRange {
  final int low;
  final int high;
  final int length;

  const _CodeRange(this.low, this.high, this.length);
}

class _UnicodeRange {
  final int start;
  final int end;
  final List<int> dstCodeUnits;

  const _UnicodeRange(this.start, this.end, this.dstCodeUnits);

  String lookup(int code) {
    final units = List<int>.from(dstCodeUnits);
    var delta = code - start;
    var i = units.length - 1;
    while (i >= 0 && delta > 0) {
      final value = units[i] + delta;
      units[i] = value & 0xFFFF;
      delta = value >> 16;
      i--;
    }
    return String.fromCharCodes(units);
  }
}

class _CidRange {
  final int start;
  final int end;
  final int cidStart;

  const _CidRange(this.start, this.end, this.cidStart);

  int lookup(int code) => cidStart + (code - start);
}

/// A parsed PDF CMap (ToUnicode or CID encoding).
class CMap {
  final List<_CodeRange> _codespaceRanges;
  final Map<int, String> _unicodeMap;
  final List<_UnicodeRange> _unicodeRanges;
  final Map<int, int> _cidMap;
  final List<_CidRange> _cidRanges;

  CMap._(
    this._codespaceRanges,
    this._unicodeMap,
    this._unicodeRanges,
    this._cidMap,
    this._cidRanges,
  );

  bool get isEmpty =>
      _codespaceRanges.isEmpty &&
      _unicodeMap.isEmpty &&
      _unicodeRanges.isEmpty &&
      _cidMap.isEmpty &&
      _cidRanges.isEmpty;

  bool get hasUnicode => _unicodeMap.isNotEmpty || _unicodeRanges.isNotEmpty;

  bool get hasCid => _cidMap.isNotEmpty || _cidRanges.isNotEmpty;

  /// Parses a CMap from decoded stream bytes.
  static CMap parse(Uint8List data) {
    final codespaceRanges = <_CodeRange>[];
    final unicodeMap = <int, String>{};
    final unicodeRanges = <_UnicodeRange>[];
    final cidMap = <int, int>{};
    final cidRanges = <_CidRange>[];

    final lexer = PdfLexer(data, allowRefs: false);
    while (true) {
      lexer.skipWhitespace();
      if (lexer.isAtEnd) break;
      final token = lexer.parseValue();
      if (token is! PdfKeyword) continue;
      switch (token.name) {
        case 'begincodespacerange':
          while (true) {
            final low = _nextValue(lexer);
            if (low == null) break;
            if (low is PdfKeyword && low.name == 'endcodespacerange') break;
            final high = _nextValue(lexer);
            if (high == null) break;
            if (low is PdfString && high is PdfString) {
              final lowBytes = low.bytes;
              final highBytes = high.bytes;
              final len = lowBytes.length;
              if (len > 0 && len == highBytes.length) {
                codespaceRanges.add(
                  _CodeRange(
                    _bytesToInt(lowBytes),
                    _bytesToInt(highBytes),
                    len,
                  ),
                );
              }
            }
          }
          break;
        case 'beginbfchar':
          while (true) {
            final src = _nextValue(lexer);
            if (src == null) break;
            if (src is PdfKeyword && src.name == 'endbfchar') break;
            final dst = _nextValue(lexer);
            if (dst == null) break;
            if (src is PdfString && dst is PdfString) {
              unicodeMap[_bytesToInt(src.bytes)] = _decodeUtf16Be(dst.bytes);
            }
          }
          break;
        case 'beginbfrange':
          while (true) {
            final lo = _nextValue(lexer);
            if (lo == null) break;
            if (lo is PdfKeyword && lo.name == 'endbfrange') break;
            final hi = _nextValue(lexer);
            if (hi == null) break;
            final dst = _nextValue(lexer);
            if (dst == null) break;
            if (lo is! PdfString || hi is! PdfString) continue;
            final start = _bytesToInt(lo.bytes);
            final end = _bytesToInt(hi.bytes);
            if (end < start) continue;
            if (dst is List) {
              for (var i = 0; i <= end - start && i < dst.length; i++) {
                final item = dst[i];
                if (item is PdfString) {
                  unicodeMap[start + i] = _decodeUtf16Be(item.bytes);
                }
              }
            } else if (dst is PdfString) {
              final codeUnits = _bytesToCodeUnits(dst.bytes);
              if (end - start <= 256) {
                for (var code = start; code <= end; code++) {
                  unicodeMap[code] = _incrementCodeUnits(
                    codeUnits,
                    code - start,
                  );
                }
              } else {
                unicodeRanges.add(_UnicodeRange(start, end, codeUnits));
              }
            }
          }
          break;
        case 'begincidchar':
          while (true) {
            final src = _nextValue(lexer);
            if (src == null) break;
            if (src is PdfKeyword && src.name == 'endcidchar') break;
            final cid = _nextValue(lexer);
            if (cid == null) break;
            if (src is PdfString && cid is num) {
              cidMap[_bytesToInt(src.bytes)] = cid.toInt();
            }
          }
          break;
        case 'begincidrange':
          while (true) {
            final lo = _nextValue(lexer);
            if (lo == null) break;
            if (lo is PdfKeyword && lo.name == 'endcidrange') break;
            final hi = _nextValue(lexer);
            if (hi == null) break;
            final cid = _nextValue(lexer);
            if (cid == null) break;
            if (lo is PdfString && hi is PdfString && cid is num) {
              final start = _bytesToInt(lo.bytes);
              final end = _bytesToInt(hi.bytes);
              if (end >= start) {
                cidRanges.add(_CidRange(start, end, cid.toInt()));
              }
            }
          }
          break;
        default:
          break;
      }
    }

    unicodeRanges.sort((a, b) => a.start.compareTo(b.start));
    cidRanges.sort((a, b) => a.start.compareTo(b.start));
    return CMap._(
      codespaceRanges,
      unicodeMap,
      unicodeRanges,
      cidMap,
      cidRanges,
    );
  }

  static Object? _nextValue(PdfLexer lexer) {
    lexer.skipWhitespace();
    if (lexer.isAtEnd) return null;
    return lexer.parseValue();
  }

  static int _bytesToInt(Uint8List bytes) {
    var value = 0;
    for (final b in bytes) {
      value = (value << 8) | b;
    }
    return value;
  }

  static List<int> _bytesToCodeUnits(Uint8List bytes) {
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    if (bytes.length.isOdd) {
      units.add(bytes.last);
    }
    return units.isEmpty ? [0] : units;
  }

  static String _decodeUtf16Be(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    if (bytes.length.isOdd) {
      return String.fromCharCodes(bytes);
    }
    final units = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }

  static String _incrementCodeUnits(List<int> codeUnits, int delta) {
    final units = List<int>.from(codeUnits);
    var i = units.length - 1;
    while (i >= 0 && delta > 0) {
      final value = units[i] + delta;
      units[i] = value & 0xFFFF;
      delta = value >> 16;
      i--;
    }
    return String.fromCharCodes(units);
  }

  /// Returns the Unicode string for [code], or null if not mapped.
  String? lookupUnicode(int code) {
    final direct = _unicodeMap[code];
    if (direct != null) return direct;
    if (_unicodeRanges.isNotEmpty) {
      var lo = 0;
      var hi = _unicodeRanges.length - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final range = _unicodeRanges[mid];
        if (code < range.start) {
          hi = mid - 1;
        } else if (code > range.end) {
          lo = mid + 1;
        } else {
          return range.lookup(code);
        }
      }
    }
    return null;
  }

  /// Returns the CID for [code], or null if not mapped.
  int? lookupCid(int code) {
    final direct = _cidMap[code];
    if (direct != null) return direct;
    if (_cidRanges.isNotEmpty) {
      var lo = 0;
      var hi = _cidRanges.length - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final range = _cidRanges[mid];
        if (code < range.start) {
          hi = mid - 1;
        } else if (code > range.end) {
          lo = mid + 1;
        } else {
          return range.lookup(code);
        }
      }
    }
    return null;
  }

  /// Determines the code length at [offset] using the codespace ranges.
  int codeLength(Uint8List bytes, int offset, {int defaultLength = 2}) {
    if (_codespaceRanges.isEmpty) return defaultLength;
    for (final range in _codespaceRanges) {
      final len = range.length;
      if (offset + len > bytes.length) continue;
      var code = 0;
      for (var i = 0; i < len; i++) {
        code = (code << 8) | bytes[offset + i];
      }
      if (code >= range.low && code <= range.high) return len;
    }
    return defaultLength;
  }

  /// Reads a code at [offset] and returns `(code, length)`.
  (int, int) readCode(Uint8List bytes, int offset, {int defaultLength = 2}) {
    final len = codeLength(bytes, offset, defaultLength: defaultLength);
    var code = 0;
    final end = offset + len <= bytes.length ? offset + len : bytes.length;
    for (var i = offset; i < end; i++) {
      code = (code << 8) | bytes[i];
    }
    return (code, end - offset);
  }
}
