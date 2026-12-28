import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_parser/pdf_parser.dart';

import 'asset_loader_web.dart'
    if (dart.library.io) 'asset_loader_io.dart'
    as asset_loader;

/// Loads a sample PDF cloned from py-pdf/sample-files.
///
/// Run `dart run test/setup.dart` to clone the sample files into
/// `local/sample-files/` if they are missing.
Future<Uint8List> loadAsset(String name) => asset_loader.loadAsset(name);

/// Loads a sample PDF and creates a [PdfExtractor] for it.
Future<PdfExtractor> loadExtractor(String name) async =>
    PdfExtractor.fromBytes(await loadAsset(name));

/// Builds simple PDFs with a classic cross-reference table.
class PdfBuilder {
  final List<Uint8List?> _bodies = [null];

  int get objectCount => _bodies.length - 1;

  int reserveObject() {
    _bodies.add(null);
    return _bodies.length - 1;
  }

  int addObject(String body) {
    final n = reserveObject();
    setObject(n, body);
    return n;
  }

  void setObject(int n, String body) {
    _bodies[n] = Uint8List.fromList(latin1.encode(body));
  }

  int addStream(String dictEntries, List<int> data, {bool flate = false}) {
    final n = reserveObject();
    setStream(n, dictEntries, data, flate: flate);
    return n;
  }

  void setStream(
    int n,
    String dictEntries,
    List<int> data, {
    bool flate = false,
  }) {
    _bodies[n] = streamBody(dictEntries, data, flate: flate);
  }

  static Uint8List streamBody(
    String dictEntries,
    List<int> data, {
    bool flate = false,
  }) {
    final bytes = flate ? const ZLibEncoder().encodeBytes(data) : data;
    final filter = flate ? '/Filter /FlateDecode ' : '';
    final builder = BytesBuilder(copy: false);
    builder.add(
      latin1.encode(
        '<< $dictEntries $filter/Length ${bytes.length} >>\nstream\n',
      ),
    );
    builder.add(bytes);
    builder.add(latin1.encode('\nendstream'));
    return builder.takeBytes();
  }

  Uint8List build({required int root}) {
    final builder = BytesBuilder(copy: false);
    builder.add(latin1.encode('%PDF-1.7\n%\xE2\xE3\xCF\xD3\n'));
    final count = _bodies.length - 1;
    final offsets = List<int>.filled(count + 1, 0);
    for (var i = 1; i <= count; i++) {
      final body = _bodies[i];
      if (body == null) {
        throw StateError('Object $i was reserved but never set');
      }
      offsets[i] = builder.length;
      builder.add(latin1.encode('$i 0 obj\n'));
      builder.add(body);
      builder.add(latin1.encode('\nendobj\n'));
    }
    final xrefOffset = builder.length;
    builder.add(latin1.encode('xref\n0 ${count + 1}\n'));
    builder.add(latin1.encode('0000000000 65535 f \n'));
    for (var i = 1; i <= count; i++) {
      final off = offsets[i].toString().padLeft(10, '0');
      builder.add(latin1.encode('$off 00000 n \n'));
    }
    builder.add(
      latin1.encode(
        'trailer\n<< /Size ${count + 1} /Root $root 0 R >>\n'
        'startxref\n$xrefOffset\n%%EOF\n',
      ),
    );
    return builder.takeBytes();
  }
}

/// Appends an incremental update to a PDF built with [PdfBuilder].
Uint8List appendIncrementalUpdate(
  Uint8List base,
  Map<int, List<int>> updatedObjects, {
  required int root,
  required int size,
}) {
  final oldXref = _lastXrefOffset(base);
  final builder = BytesBuilder(copy: false)..add(base);
  if (base.isNotEmpty && base.last != 0x0A) {
    builder.addByte(0x0A);
  }
  final keys = updatedObjects.keys.toList()..sort();
  final offsets = <int, int>{};
  for (final num in keys) {
    offsets[num] = builder.length;
    builder.add(latin1.encode('$num 0 obj\n'));
    builder.add(updatedObjects[num]!);
    builder.add(latin1.encode('\nendobj\n'));
  }
  final xrefOffset = builder.length;
  builder.add(latin1.encode('xref\n'));
  for (final num in keys) {
    builder.add(latin1.encode('$num 1\n'));
    final off = offsets[num]!.toString().padLeft(10, '0');
    builder.add(latin1.encode('$off 00000 n \n'));
  }
  builder.add(
    latin1.encode(
      'trailer\n<< /Size $size /Root $root 0 R /Prev $oldXref >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    ),
  );
  return builder.takeBytes();
}

/// Replaces the startxref offset with 0 to force fallback reconstruction.
Uint8List corruptStartXref(Uint8List pdf) {
  final pos = _lastIndexOfAscii(pdf, 'startxref');
  if (pos < 0) return pdf;
  var i = pos + 9;
  while (i < pdf.length && _isWhitespace(pdf[i])) {
    i++;
  }
  final start = i;
  while (i < pdf.length && pdf[i] >= 0x30 && pdf[i] <= 0x39) {
    i++;
  }
  final out = BytesBuilder(copy: false);
  out.add(pdf.sublist(0, start));
  out.addByte(0x30);
  out.add(pdf.sublist(i));
  return out.takeBytes();
}

int _lastXrefOffset(Uint8List pdf) {
  final pos = _lastIndexOfAscii(pdf, 'startxref');
  if (pos < 0) return 0;
  var i = pos + 9;
  while (i < pdf.length && _isWhitespace(pdf[i])) {
    i++;
  }
  var value = 0;
  while (i < pdf.length && pdf[i] >= 0x30 && pdf[i] <= 0x39) {
    value = value * 10 + (pdf[i] - 0x30);
    i++;
  }
  return value;
}

int _lastIndexOfAscii(Uint8List bytes, String pattern) {
  final len = pattern.length;
  final first = pattern.codeUnitAt(0);
  for (var i = bytes.length - len; i >= 0; i--) {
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

bool _isWhitespace(int c) =>
    c == 0x00 || c == 0x09 || c == 0x0A || c == 0x0C || c == 0x0D || c == 0x20;

/// Encodes bytes as ASCIIHexDecode data (including the `>` terminator).
List<int> encodeAsciiHex(List<int> data) {
  final out = <int>[];
  const hex = '0123456789ABCDEF';
  for (final b in data) {
    out.add(hex.codeUnitAt((b >> 4) & 0xF));
    out.add(hex.codeUnitAt(b & 0xF));
  }
  out.add(0x3E); // >
  return out;
}

/// Encodes bytes as ASCII85Decode data (including the `~>` terminator).
List<int> encodeAscii85(List<int> data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    final remaining = data.length - i;
    final count = remaining >= 4 ? 4 : remaining;
    var value = 0;
    for (var j = 0; j < 4; j++) {
      value = (value << 8) | (j < count ? data[i + j] : 0);
    }
    if (count == 4 && value == 0) {
      out.add(0x7A); // z
    } else {
      final chars = List<int>.filled(5, 0);
      var v = value;
      for (var j = 4; j >= 0; j--) {
        chars[j] = (v % 85) + 33;
        v ~/= 85;
      }
      out.addAll(chars.sublist(0, count + 1));
    }
    i += count;
  }
  out.add(0x7E); // ~
  out.add(0x3E); // >
  return out;
}

/// Encodes bytes as RunLengthDecode data.
List<int> encodeRunLength(List<int> data) {
  final out = <int>[];
  var i = 0;
  while (i < data.length) {
    var run = 1;
    while (i + run < data.length && data[i + run] == data[i] && run < 128) {
      run++;
    }
    if (run >= 3) {
      out.add(257 - run);
      out.add(data[i]);
      i += run;
    } else {
      final start = i;
      var literal = 0;
      while (i < data.length && literal < 128) {
        var nextRun = 1;
        while (i + nextRun < data.length &&
            data[i + nextRun] == data[i] &&
            nextRun < 128) {
          nextRun++;
        }
        if (nextRun >= 3) break;
        i++;
        literal++;
      }
      out.add(literal - 1);
      out.addAll(data.sublist(start, start + literal));
    }
  }
  out.add(128);
  return out;
}

/// Applies TIFF predictor 2 (8-bit samples) to image data.
List<int> encodeTiffPredictor(
  List<int> data,
  int colors,
  int columns,
  int rows,
) {
  final out = Uint8List.fromList(data);
  final rowBytes = columns * colors;
  for (var row = 0; row < rows; row++) {
    final start = row * rowBytes;
    for (var i = rowBytes - 1; i >= colors; i--) {
      out[start + i] = (out[start + i] - out[start + i - colors]) & 0xFF;
    }
  }
  return out;
}

/// A decoded PNG image (8-bit gray, RGB, or RGBA).
class PngImage {
  final int width;
  final int height;
  final int colorType;
  final Uint8List pixels;

  const PngImage(this.width, this.height, this.colorType, this.pixels);

  int get components => colorType == 0
      ? 1
      : colorType == 2
      ? 3
      : 4;

  List<int> pixel(int x, int y) {
    final c = components;
    final o = (y * width + x) * c;
    return pixels.sublist(o, o + c);
  }
}

/// Decodes an 8-bit PNG produced by the parser.
PngImage decodePng(Uint8List png) {
  if (png.length < 8 ||
      png[0] != 137 ||
      png[1] != 80 ||
      png[2] != 78 ||
      png[3] != 71) {
    throw const FormatException('Not a PNG');
  }
  var pos = 8;
  int? width;
  int? height;
  int? colorType;
  final idat = BytesBuilder(copy: false);
  while (pos + 8 <= png.length) {
    final length =
        (png[pos] << 24) |
        (png[pos + 1] << 16) |
        (png[pos + 2] << 8) |
        png[pos + 3];
    final type = String.fromCharCodes(png, pos + 4, pos + 8);
    final dataStart = pos + 8;
    final dataEnd = dataStart + length;
    if (dataEnd > png.length) break;
    if (type == 'IHDR') {
      width =
          (png[dataStart] << 24) |
          (png[dataStart + 1] << 16) |
          (png[dataStart + 2] << 8) |
          png[dataStart + 3];
      height =
          (png[dataStart + 4] << 24) |
          (png[dataStart + 5] << 16) |
          (png[dataStart + 6] << 8) |
          png[dataStart + 7];
      colorType = png[dataStart + 9];
    } else if (type == 'IDAT') {
      idat.add(png.sublist(dataStart, dataEnd));
    } else if (type == 'IEND') {
      break;
    }
    pos = dataEnd + 4; // skip CRC
  }
  if (width == null || height == null || colorType == null) {
    throw const FormatException('Missing IHDR');
  }
  final raw = const ZLibDecoder().decodeBytes(idat.takeBytes());
  final components = colorType == 0
      ? 1
      : colorType == 2
      ? 3
      : 4;
  final rowBytes = width * components;
  final out = Uint8List(height * rowBytes);
  var offset = 0;
  var prev = Uint8List(rowBytes);
  for (var y = 0; y < height; y++) {
    final filter = raw[offset++];
    final rowStart = y * rowBytes;
    for (var i = 0; i < rowBytes; i++) {
      final value = raw[offset + i];
      final left = i >= components ? out[rowStart + i - components] : 0;
      final up = prev[i];
      final upLeft = i >= components ? prev[i - components] : 0;
      int result;
      switch (filter) {
        case 1:
          result = value + left;
          break;
        case 2:
          result = value + up;
          break;
        case 3:
          result = value + ((left + up) >> 1);
          break;
        case 4:
          result = value + _paeth(left, up, upLeft);
          break;
        default:
          result = value;
          break;
      }
      out[rowStart + i] = result & 0xFF;
    }
    offset += rowBytes;
    prev = Uint8List.sublistView(out, rowStart, rowStart + rowBytes);
  }
  return PngImage(width, height, colorType, out);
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

/// Builds a minimal TrueType font whose cmap maps 'A' (0x41) to GID 1.
Uint8List makeFakeTrueTypeFont() {
  final bytes = Uint8List(72);
  final bd = ByteData.sublistView(bytes);
  // sfnt header
  bd.setUint32(0, 0x00010000, Endian.big);
  bd.setUint16(4, 1, Endian.big); // numTables
  // table record for 'cmap'
  bytes.setRange(12, 16, 'cmap'.codeUnits);
  bd.setUint32(20, 28, Endian.big); // offset
  bd.setUint32(24, 44, Endian.big); // length
  // cmap header
  bd.setUint16(28, 0, Endian.big); // version
  bd.setUint16(30, 1, Endian.big); // numTables
  bd.setUint16(32, 3, Endian.big); // platformID
  bd.setUint16(34, 1, Endian.big); // encodingID
  bd.setUint32(36, 12, Endian.big); // subtable offset
  // format 4 subtable at 40
  final off = 40;
  bd.setUint16(off, 4, Endian.big); // format
  bd.setUint16(off + 2, 32, Endian.big); // length
  bd.setUint16(off + 4, 0, Endian.big); // language
  bd.setUint16(off + 6, 4, Endian.big); // segCountX2
  bd.setUint16(off + 8, 0, Endian.big); // searchRange
  bd.setUint16(off + 10, 0, Endian.big); // entrySelector
  bd.setUint16(off + 12, 0, Endian.big); // rangeShift
  // endCode
  bd.setUint16(off + 14, 0x0041, Endian.big);
  bd.setUint16(off + 16, 0xFFFF, Endian.big);
  // reservedPad
  bd.setUint16(off + 18, 0, Endian.big);
  // startCode
  bd.setUint16(off + 20, 0x0041, Endian.big);
  bd.setUint16(off + 22, 0xFFFF, Endian.big);
  // idDelta
  bd.setUint16(off + 24, 0xFFC0, Endian.big);
  bd.setUint16(off + 26, 0x0001, Endian.big);
  // idRangeOffset
  bd.setUint16(off + 28, 0, Endian.big);
  bd.setUint16(off + 30, 0, Endian.big);
  return bytes;
}

/// Builds a minimal Type1 font program with a built-in encoding.
Uint8List makeType1FontProgram() {
  const program = '''%!PS-AdobeFont-1.0: Fake 1.0
11 dict begin
/FontInfo 2 dict dup begin /FullName (Fake) readonly def end readonly def
/Encoding 256 array
0 1 255 {1 index exch /.notdef put} for
dup 12 /fi put
dup 65 /A put
readonly def
currentdict end
currentfile eexec
''';
  return Uint8List.fromList(latin1.encode(program));
}
