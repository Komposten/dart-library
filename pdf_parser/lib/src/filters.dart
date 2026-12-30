import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:brotli/brotli.dart';
import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/objects.dart';

/// Resolves indirect references to their values.
typedef PdfResolver = Object? Function(Object? value);

/// Result of decoding a stream's filter chain.
class DecodedStream {
  final Uint8List data;

  /// Filters that were not applied because they are image codecs and
  /// [stopAtImageCodec] was true.
  final List<String> remainingFilters;

  const DecodedStream(this.data, this.remainingFilters);
}

const _imageCodecs = {
  'DCTDecode',
  'JPXDecode',
  'CCITTFaxDecode',
  'JBIG2Decode',
};

String _normalizeFilterName(String name) {
  switch (name) {
    case 'Fl':
      return 'FlateDecode';
    case 'AHx':
      return 'ASCIIHexDecode';
    case 'A85':
      return 'ASCII85Decode';
    case 'LZW':
      return 'LZWDecode';
    case 'RL':
      return 'RunLengthDecode';
    case 'DCT':
      return 'DCTDecode';
    case 'CCF':
      return 'CCITTFaxDecode';
    default:
      return name;
  }
}

/// Returns the normalized filter names for a stream dictionary.
List<String> streamFilterNames(PdfDict dict, PdfResolver resolve) {
  final filter = resolve(dict['Filter']);
  if (filter == null) return const [];
  if (filter is String) return [_normalizeFilterName(filter)];
  if (filter is List) {
    final result = <String>[];
    for (final item in filter) {
      final resolved = resolve(item);
      if (resolved is String) result.add(_normalizeFilterName(resolved));
    }
    return result;
  }
  return const [];
}

/// Returns the decode parameters for each filter in [count].
List<PdfDict?> streamDecodeParms(PdfDict dict, PdfResolver resolve, int count) {
  final parms = resolve(dict['DecodeParms']);
  final result = List<PdfDict?>.filled(count, null);
  if (parms is Map) {
    if (count > 0) result[0] = parms.cast<String, Object?>();
  } else if (parms is List) {
    for (var i = 0; i < count && i < parms.length; i++) {
      final item = resolve(parms[i]);
      if (item is Map) result[i] = item.cast<String, Object?>();
    }
  }
  return result;
}

/// Decodes a stream's filter chain.
///
/// If [stopAtImageCodec] is true, decoding stops at the first image codec
/// (DCT/JPX/CCITT/JBIG2) and the remaining filters are returned in
/// [DecodedStream.remainingFilters].
DecodedStream decodeStreamData(
  PdfStream stream,
  PdfResolver resolve, {
  bool stopAtImageCodec = false,
}) {
  final filters = streamFilterNames(stream.dict, resolve);
  if (filters.isEmpty) {
    return DecodedStream(stream.data, const []);
  }
  final parms = streamDecodeParms(stream.dict, resolve, filters.length);
  var data = stream.data;
  for (var i = 0; i < filters.length; i++) {
    final filter = filters[i];
    if (_imageCodecs.contains(filter)) {
      if (stopAtImageCodec) {
        return DecodedStream(data, filters.sublist(i));
      }
      throw PdfUnsupportedException(
        'Cannot decode image filter $filter in a content stream',
      );
    }
    final p = parms[i];
    switch (filter) {
      case 'FlateDecode':
        data = _flateDecode(data, p);
        break;
      case 'ASCIIHexDecode':
        data = _asciiHexDecode(data);
        break;
      case 'ASCII85Decode':
        data = _ascii85Decode(data);
        break;
      case 'RunLengthDecode':
        data = _runLengthDecode(data);
        break;
      case 'LZWDecode':
        data = _lzwDecode(data, p);
        break;
      case 'BrotliDecode':
        data = _brotliDecode(data, p);
        break;
      case 'Crypt':
        throw const PdfUnsupportedException('Crypt filters are not supported');
      default:
        throw PdfUnsupportedException('Unsupported stream filter: $filter');
    }
  }
  return DecodedStream(data, const []);
}

Uint8List _flateDecode(Uint8List data, PdfDict? parms) {
  if (data.isEmpty) return Uint8List(0);
  Uint8List bytes;
  if (_hasZlibHeader(data)) {
    try {
      bytes = const ZLibDecoder().decodeBytes(data);
    } catch (_) {
      try {
        bytes = const ZLibDecoder().decodeBytes(data, raw: true);
      } catch (e) {
        throw PdfFormatException('Invalid FlateDecode stream: $e');
      }
    }
  } else {
    try {
      bytes = const ZLibDecoder().decodeBytes(data, raw: true);
    } catch (e) {
      throw PdfFormatException('Invalid FlateDecode stream: $e');
    }
  }
  return _applyPredictor(bytes, parms);
}

Uint8List _brotliDecode(Uint8List data, PdfDict? parms) {
  if (data.isEmpty) return Uint8List(0);
  Uint8List bytes;
  try {
    bytes = brotli.decode(data);
  } catch (e) {
    throw PdfFormatException('Invalid BrotliDecode stream: $e');
  }
  return _applyPredictor(bytes, parms);
}

bool _hasZlibHeader(Uint8List data) {
  if (data.length < 2) return false;
  final cmf = data[0];
  final flg = data[1];
  return (cmf & 0x0F) == 8 && ((cmf << 8) | flg) % 31 == 0;
}

Uint8List _applyPredictor(Uint8List data, PdfDict? parms) {
  if (parms == null) return data;
  final predictor = parms['Predictor'];
  if (predictor is! int || predictor <= 1) return data;
  final colors = parms['Colors'] is int ? parms['Colors'] as int : 1;
  final bpc = parms['BitsPerComponent'] is int
      ? parms['BitsPerComponent'] as int
      : 8;
  final columns = parms['Columns'] is int ? parms['Columns'] as int : 1;
  if (predictor == 2) {
    return _tiffPredictor(data, colors, bpc, columns);
  }
  if (predictor >= 10) {
    return _pngPredictor(data, colors, bpc, columns);
  }
  return data;
}

Uint8List _pngPredictor(Uint8List data, int colors, int bpc, int columns) {
  final rowBytes = (columns * colors * bpc + 7) ~/ 8;
  if (rowBytes <= 0) return data;
  var bpp = (colors * bpc + 7) ~/ 8;
  if (bpp < 1) bpp = 1;
  final stride = rowBytes + 1;
  final rows = (data.length + stride - 1) ~/ stride;
  final out = Uint8List(rows * rowBytes);
  var prev = Uint8List(rowBytes);
  var offset = 0;
  for (var row = 0; row < rows; row++) {
    final filterType = offset < data.length ? data[offset++] : 0;
    final rowStart = row * rowBytes;
    for (var i = 0; i < rowBytes; i++) {
      final raw = offset + i < data.length ? data[offset + i] : 0;
      final left = i >= bpp ? out[rowStart + i - bpp] : 0;
      final up = prev[i];
      final upLeft = i >= bpp ? prev[i - bpp] : 0;
      int value;
      switch (filterType) {
        case 1: // Sub
          value = raw + left;
          break;
        case 2: // Up
          value = raw + up;
          break;
        case 3: // Average
          value = raw + ((left + up) >> 1);
          break;
        case 4: // Paeth
          value = raw + _paeth(left, up, upLeft);
          break;
        default:
          value = raw;
          break;
      }
      out[rowStart + i] = value & 0xFF;
    }
    offset += rowBytes;
    prev = Uint8List.sublistView(out, rowStart, rowStart + rowBytes);
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List _tiffPredictor(Uint8List data, int colors, int bpc, int columns) {
  final samplesPerRow = columns * colors;
  final rowBytes = (samplesPerRow * bpc + 7) ~/ 8;
  if (rowBytes <= 0) return data;
  final rows = data.length ~/ rowBytes;
  final out = Uint8List.fromList(data);
  final mask = (1 << bpc) - 1;
  for (var row = 0; row < rows; row++) {
    final rowStart = row * rowBytes;
    if (bpc == 8) {
      for (var i = colors; i < samplesPerRow; i++) {
        final idx = rowStart + i;
        out[idx] = (out[idx] + out[idx - colors]) & 0xFF;
      }
    } else if (bpc == 16) {
      for (var i = colors; i < samplesPerRow; i++) {
        final idx = rowStart + i * 2;
        final prevIdx = rowStart + (i - colors) * 2;
        final value =
            ((out[idx] << 8) | out[idx + 1]) +
            ((out[prevIdx] << 8) | out[prevIdx + 1]);
        final masked = value & 0xFFFF;
        out[idx] = (masked >> 8) & 0xFF;
        out[idx + 1] = masked & 0xFF;
      }
    } else {
      // Bit-packed samples (1, 2, or 4 bits).
      final samples = <int>[];
      for (var i = 0; i < samplesPerRow; i++) {
        samples.add(_readSample(out, rowStart, i, bpc));
      }
      for (var i = colors; i < samplesPerRow; i++) {
        samples[i] = (samples[i] + samples[i - colors]) & mask;
      }
      for (var i = 0; i < rowBytes; i++) {
        out[rowStart + i] = 0;
      }
      for (var i = 0; i < samplesPerRow; i++) {
        _writeSample(out, rowStart, i, bpc, samples[i]);
      }
    }
  }
  return out;
}

int _readSample(Uint8List data, int rowStart, int index, int bpc) {
  final bitPos = index * bpc;
  final bytePos = rowStart + (bitPos >> 3);
  final bitOffset = bitPos & 7;
  final bits = (data[bytePos] >> (8 - bpc - bitOffset)) & ((1 << bpc) - 1);
  return bits;
}

void _writeSample(Uint8List data, int rowStart, int index, int bpc, int value) {
  final bitPos = index * bpc;
  final bytePos = rowStart + (bitPos >> 3);
  final bitOffset = bitPos & 7;
  final shift = 8 - bpc - bitOffset;
  final mask = ((1 << bpc) - 1) << shift;
  data[bytePos] = (data[bytePos] & ~mask) | ((value << shift) & mask);
}

Uint8List _asciiHexDecode(Uint8List data) {
  final out = <int>[];
  var high = -1;
  for (final c in data) {
    if (c == 0x3E) break; // >
    if (PdfLexerWhitespace.isWhitespace(c)) continue;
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
  return Uint8List.fromList(out);
}

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

Uint8List _ascii85Decode(Uint8List data) {
  final out = <int>[];
  final group = <int>[];
  var i = 0;
  while (i < data.length) {
    final c = data[i++];
    if (PdfLexerWhitespace.isWhitespace(c)) continue;
    if (c == 0x7E) {
      // ~> terminator
      if (i < data.length && data[i] == 0x3E) break;
      continue;
    }
    if (c == 0x7A && group.isEmpty) {
      // z = four zero bytes
      out.addAll(const [0, 0, 0, 0]);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    group.add(c - 0x21);
    if (group.length == 5) {
      var value = 0;
      for (final v in group) {
        value = value * 85 + v;
      }
      out.add((value >> 24) & 0xFF);
      out.add((value >> 16) & 0xFF);
      out.add((value >> 8) & 0xFF);
      out.add(value & 0xFF);
      group.clear();
    }
  }
  if (group.isNotEmpty) {
    final count = group.length;
    while (group.length < 5) {
      group.add(84); // 'u'
    }
    var value = 0;
    for (final v in group) {
      value = value * 85 + v;
    }
    final bytes = [
      (value >> 24) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 8) & 0xFF,
      value & 0xFF,
    ];
    out.addAll(bytes.sublist(0, count - 1));
  }
  return Uint8List.fromList(out);
}

Uint8List _runLengthDecode(Uint8List data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    final length = data[i++];
    if (length == 128) break;
    if (length < 128) {
      final count = length + 1;
      final end = (i + count).clamp(0, data.length);
      out.addAll(data.sublist(i, end));
      i = end;
    } else {
      if (i >= data.length) break;
      final count = 257 - length;
      final value = data[i++];
      for (var j = 0; j < count; j++) {
        out.add(value);
      }
    }
  }
  return Uint8List.fromList(out);
}

Uint8List _lzwDecode(Uint8List data, PdfDict? parms) {
  final earlyChange = parms != null && parms['EarlyChange'] is int
      ? parms['EarlyChange'] as int
      : 1;
  final table = List<List<int>?>.filled(4096, null);
  void resetTable() {
    for (var i = 0; i < 256; i++) {
      table[i] = [i];
    }
    for (var i = 256; i < 4096; i++) {
      table[i] = null;
    }
  }

  resetTable();
  var nextCode = 258;
  var codeWidth = 9;
  List<int>? prev;
  final out = BytesBuilder(copy: false);

  var bytePos = 0;
  var bitBuffer = 0;
  var bitCount = 0;

  int readCode() {
    while (bitCount < codeWidth) {
      if (bytePos >= data.length) return -1;
      bitBuffer = (bitBuffer << 8) | data[bytePos++];
      bitCount += 8;
    }
    final code = (bitBuffer >> (bitCount - codeWidth)) & ((1 << codeWidth) - 1);
    bitCount -= codeWidth;
    bitBuffer &= (1 << bitCount) - 1;
    return code;
  }

  while (true) {
    final code = readCode();
    if (code < 0) break;
    if (code == 256) {
      resetTable();
      nextCode = 258;
      codeWidth = 9;
      prev = null;
      continue;
    }
    if (code == 257) break;
    List<int> entry;
    if (code < nextCode && table[code] != null) {
      entry = table[code]!;
    } else if (code == nextCode && prev != null) {
      entry = [...prev, prev[0]];
    } else {
      throw PdfFormatException('Invalid LZW code $code');
    }
    out.add(entry);
    if (prev != null && nextCode < 4096) {
      table[nextCode] = [...prev, entry[0]];
      nextCode++;
      if (nextCode + earlyChange == (1 << codeWidth) && codeWidth < 12) {
        codeWidth++;
      }
    }
    prev = entry;
  }
  return out.takeBytes();
}

/// Local whitespace helper to avoid importing the lexer (and a cycle).
class PdfLexerWhitespace {
  static bool isWhitespace(int c) =>
      c == 0x00 ||
      c == 0x09 ||
      c == 0x0A ||
      c == 0x0C ||
      c == 0x0D ||
      c == 0x20;
}
