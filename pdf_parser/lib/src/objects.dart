import 'dart:convert';
import 'dart:typed_data';

/// A PDF dictionary. Keys are PDF names without the leading slash.
typedef PdfDict = Map<String, Object?>;

/// A PDF array.
typedef PdfArray = List<Object?>;

/// An indirect object reference (`number generation R`).
class PdfRef {
  final int number;
  final int generation;

  const PdfRef(this.number, this.generation);

  @override
  bool operator ==(Object other) =>
      other is PdfRef &&
      other.number == number &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(number, generation);

  @override
  String toString() => '$number $generation R';
}

/// A PDF string object. PDF strings are byte sequences, not necessarily text.
class PdfString {
  final Uint8List bytes;

  const PdfString(this.bytes);

  int get length => bytes.length;

  /// Decodes the string as PDF text.
  ///
  /// Handles UTF-16BE/LE and UTF-8 BOMs, and otherwise falls back to
  /// PDFDocEncoding (which is close to Latin-1 for the common range).
  String toText() {
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16Be(bytes, 2);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16Le(bytes, 2);
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    return _decodePdfDocEncoding(bytes);
  }

  static String _decodeUtf16Be(Uint8List bytes, int start) {
    final codes = <int>[];
    for (var i = start; i + 1 < bytes.length; i += 2) {
      codes.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(codes);
  }

  static String _decodeUtf16Le(Uint8List bytes, int start) {
    final codes = <int>[];
    for (var i = start; i + 1 < bytes.length; i += 2) {
      codes.add(bytes[i] | (bytes[i + 1] << 8));
    }
    return String.fromCharCodes(codes);
  }

  static String _decodePdfDocEncoding(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final b in bytes) {
      if (b >= 0x80 && b <= 0x9F) {
        buffer.write(_pdfDocEncodingSpecial[b - 0x80] ?? '\uFFFD');
      } else {
        buffer.writeCharCode(b);
      }
    }
    return buffer.toString();
  }

  // PDFDocEncoding differs from Latin-1 in 0x80..0x9F.
  static const List<String?> _pdfDocEncodingSpecial = [
    '\u2022', // 0x80 bullet
    '\u2020', // 0x81 dagger
    '\u2021', // 0x82 double dagger
    '\u2026', // 0x83 ellipsis
    '\u2014', // 0x84 em dash
    '\u2013', // 0x85 en dash
    '\u0192', // 0x86 florin
    '\u2044', // 0x87 fraction slash
    '\u2039', // 0x88 single left guillemet
    '\u203A', // 0x89 single right guillemet
    '\u2212', // 0x8A minus
    '\u2030', // 0x8B per mille
    '\u201E', // 0x8C double low quote
    '\u201C', // 0x8D left double quote
    '\u201D', // 0x8E right double quote
    '\u2018', // 0x8F left single quote
    '\u2019', // 0x90 right single quote
    '\u201A', // 0x91 single low quote
    '\u2122', // 0x92 trademark
    '\uFB01', // 0x93 fi
    '\uFB02', // 0x94 fl
    '\u0141', // 0x95 L with stroke
    '\u0152', // 0x96 OE
    '\u0160', // 0x97 S caron
    '\u0178', // 0x98 Y diaeresis
    '\u017D', // 0x99 Z caron
    '\u0131', // 0x9A dotless i
    '\u0142', // 0x9B l with stroke
    '\u0153', // 0x9C oe
    '\u0161', // 0x9D s caron
    '\u017E', // 0x9E z caron
    null, // 0x9F undefined
  ];

  @override
  String toString() => 'PdfString(${bytes.length} bytes)';
}

/// A PDF stream: a dictionary plus raw (still encoded) stream bytes.
class PdfStream {
  final PdfDict dict;
  final Uint8List data;

  /// Object number if this stream came from an indirect object.
  final int? objectNumber;

  Uint8List? decoded;
  List<String>? remainingFilters;

  PdfStream(this.dict, this.data, {this.objectNumber});

  int? get length => dict['Length'] is int ? dict['Length'] as int : null;

  @override
  String toString() =>
      'PdfStream(${dict.length} entries, ${data.length} bytes)';
}

/// A bare keyword token (used for content stream operators).
class PdfKeyword {
  final String name;

  const PdfKeyword(this.name);

  @override
  String toString() => name;
}
