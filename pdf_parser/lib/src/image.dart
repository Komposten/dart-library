import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_parser/src/colorspace.dart';
import 'package:pdf_parser/src/document.dart';
import 'package:pdf_parser/src/elements.dart';
import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/filters.dart';
import 'package:pdf_parser/src/geometry.dart';
import 'package:pdf_parser/src/objects.dart';

/// The format of [PdfImage.bytes].
enum PdfImageFormat {
  /// JPEG data (DCTDecode).
  jpeg,

  /// PNG data (lossless images re-encoded as PNG).
  png,

  /// JPEG 2000 data (JPXDecode).
  jpeg2000,

  /// Raw CCITT fax data (CCITTFaxDecode).
  ccitt,

  /// Raw JBIG2 data (JBIG2Decode).
  jbig2,

  /// Raw stream bytes (unsupported filter or codec).
  raw,
}

/// An image extracted from a PDF page.
class PdfImage extends PdfElement {
  @override
  final int pageIndex;

  @override
  final PdfRect bounds;

  /// Image width in pixels.
  final int width;

  /// Image height in pixels.
  final int height;

  /// Bits per component in the source image data.
  final int bitsPerComponent;

  /// The image color space.
  final PdfColorSpace colorSpace;

  /// The stream filters declared on the image.
  final List<String> filters;

  /// The XObject resource name, if any.
  final String? name;

  /// Whether this is a stencil image mask.
  final bool isImageMask;

  /// Whether interpolation is requested.
  final bool interpolate;

  /// The format of [bytes].
  final PdfImageFormat format;

  /// Decoded stream bytes after lossless filters (for JPEG/JP2/CCITT/JBIG2
  /// this is the encoded image data; for PNG it is raw pixel data).
  final Uint8List rawBytes;

  final PdfDocument? _doc;
  final PdfStream? _smaskStream;
  final int? _smaskWidth;
  final int? _smaskHeight;
  final List<double>? _decode;

  Uint8List? _encodedBytes;
  Uint8List? _smaskBytes;

  PdfImage._({
    required this.pageIndex,
    required this.bounds,
    required this.width,
    required this.height,
    required this.bitsPerComponent,
    required this.colorSpace,
    required this.filters,
    required this.name,
    required this.isImageMask,
    required this.interpolate,
    required this.format,
    required this.rawBytes,
    required this._doc,
    required this._smaskStream,
    required this._smaskWidth,
    required this._smaskHeight,
    required this._decode,
  });

  /// Creates an image from an image XObject or inline image stream.
  factory PdfImage.fromStream(
    PdfDocument doc,
    PdfStream stream, {
    required int pageIndex,
    required PdfRect bounds,
    String? name,
  }) {
    final dict = stream.dict;
    final width = _intValue(doc, dict['Width']) ?? 0;
    final height = _intValue(doc, dict['Height']) ?? 0;
    final isImageMask = doc.resolve(dict['ImageMask']) == true;
    final bpc =
        _intValue(doc, dict['BitsPerComponent']) ?? (isImageMask ? 1 : 8);
    final interpolate = doc.resolve(dict['Interpolate']) == true;
    final filters = streamFilterNames(dict, doc.resolve);

    PdfColorSpace colorSpace;
    if (isImageMask) {
      colorSpace = const PdfColorSpace(
        name: 'ImageMask',
        components: 1,
        type: PdfColorSpaceType.unknown,
      );
    } else {
      colorSpace = PdfColorSpace.parse(doc, dict['ColorSpace']);
    }

    Uint8List rawBytes;
    PdfImageFormat format;
    try {
      final decoded = doc.decodeStream(stream, stopAtImageCodec: true);
      rawBytes = decoded.data;
      if (decoded.remainingFilters.isEmpty) {
        format = PdfImageFormat.png;
      } else {
        format = _formatForFilter(decoded.remainingFilters.first);
      }
    } on PdfException {
      rawBytes = stream.data;
      format = PdfImageFormat.raw;
    }

    PdfStream? smaskStream;
    int? smaskWidth;
    int? smaskHeight;
    final smaskVal = doc.resolve(dict['SMask']);
    if (smaskVal is PdfStream) {
      smaskStream = smaskVal;
      smaskWidth = _intValue(doc, smaskVal.dict['Width']);
      smaskHeight = _intValue(doc, smaskVal.dict['Height']);
    }

    List<double>? decode;
    final decodeVal = doc.resolve(dict['Decode']);
    if (decodeVal is List) {
      decode = <double>[];
      for (final item in decodeVal) {
        final v = doc.resolve(item);
        if (v is num) decode.add(v.toDouble());
      }
    }

    return PdfImage._(
      pageIndex: pageIndex,
      bounds: bounds,
      width: width,
      height: height,
      bitsPerComponent: bpc,
      colorSpace: colorSpace,
      filters: filters,
      name: name,
      isImageMask: isImageMask,
      interpolate: interpolate,
      format: format,
      rawBytes: rawBytes,
      doc: doc,
      smaskStream: smaskStream,
      smaskWidth: smaskWidth,
      smaskHeight: smaskHeight,
      decode: decode,
    );
  }

  static PdfImageFormat _formatForFilter(String filter) {
    switch (filter) {
      case 'DCTDecode':
        return PdfImageFormat.jpeg;
      case 'JPXDecode':
        return PdfImageFormat.jpeg2000;
      case 'CCITTFaxDecode':
        return PdfImageFormat.ccitt;
      case 'JBIG2Decode':
        return PdfImageFormat.jbig2;
      default:
        return PdfImageFormat.raw;
    }
  }

  static int? _intValue(PdfDocument doc, Object? value) {
    final v = doc.resolve(value);
    if (v is int) return v;
    if (v is num) return v.toInt();
    return null;
  }

  /// Image bytes in [format].
  ///
  /// For JPEG/JPEG2000/CCITT/JBIG2/raw images this is the encoded data. For
  /// lossless images this is a PNG re-encoding of the decoded pixels.
  Uint8List get bytes {
    if (_encodedBytes != null) return _encodedBytes!;
    if (format != PdfImageFormat.png) {
      _encodedBytes = rawBytes;
      return _encodedBytes!;
    }
    _encodedBytes = _encodePng();
    return _encodedBytes!;
  }

  /// Raw 8-bit alpha values from the soft mask, if present.
  Uint8List? get smaskBytes {
    if (_smaskBytes != null) return _smaskBytes;
    final stream = _smaskStream;
    final doc = _doc;
    if (stream == null || doc == null) return null;
    final w = _smaskWidth ?? width;
    final h = _smaskHeight ?? height;
    if (w <= 0 || h <= 0) return null;
    try {
      final decoded = doc.decodeStream(stream, stopAtImageCodec: true);
      if (decoded.remainingFilters.isNotEmpty) return null;
      final bpc = _intValue(doc, stream.dict['BitsPerComponent']) ?? 8;
      List<double>? decode;
      final decodeVal = doc.resolve(stream.dict['Decode']);
      if (decodeVal is List) {
        decode = <double>[];
        for (final item in decodeVal) {
          final v = doc.resolve(item);
          if (v is num) decode.add(v.toDouble());
        }
      }
      final samples = _decodeSamples(
        decoded.data,
        w,
        h,
        bpc,
        1,
        decode,
        indexed: false,
      );
      _smaskBytes = samples;
      return _smaskBytes;
    } catch (_) {
      return null;
    }
  }

  int? get smaskWidth => _smaskWidth;
  int? get smaskHeight => _smaskHeight;

  Uint8List _encodePng() {
    if (width <= 0 || height <= 0) return Uint8List(0);
    Uint8List pixels;
    int components;

    if (isImageMask) {
      pixels = _decodeSamples(
        rawBytes,
        width,
        height,
        bitsPerComponent,
        1,
        _decode,
        indexed: false,
      );
      components = 1;
    } else if (colorSpace.type == PdfColorSpaceType.indexed) {
      final indices = _decodeSamples(
        rawBytes,
        width,
        height,
        bitsPerComponent,
        1,
        null,
        indexed: true,
      );
      final expanded = _expandIndexed(indices, colorSpace);
      pixels = expanded.$1;
      components = expanded.$2;
    } else {
      var sourceComponents = colorSpace.components;
      if (sourceComponents <= 0) sourceComponents = 1;
      final samples = _decodeSamples(
        rawBytes,
        width,
        height,
        bitsPerComponent,
        sourceComponents,
        _decode,
        indexed: false,
      );
      if (colorSpace.isCmyk || sourceComponents == 4) {
        pixels = _cmykToRgb(samples, width * height);
        components = 3;
      } else if (sourceComponents == 1) {
        pixels = samples;
        components = 1;
      } else if (sourceComponents == 3) {
        pixels = samples;
        components = 3;
      } else if (sourceComponents > 3) {
        pixels = _takeFirstThree(samples, width * height, sourceComponents);
        components = 3;
      } else {
        // Two components (e.g. DeviceN with two colorants): use first as gray.
        pixels = _takeFirstComponent(samples, width * height, sourceComponents);
        components = 1;
      }
    }

    final alpha = smaskBytes;
    if (alpha != null &&
        alpha.length >= width * height &&
        (smaskWidth == null || smaskWidth == width) &&
        (smaskHeight == null || smaskHeight == height)) {
      if (components == 1) {
        final rgba = Uint8List(width * height * 4);
        for (var i = 0; i < width * height; i++) {
          final g = pixels[i];
          final o = i * 4;
          rgba[o] = g;
          rgba[o + 1] = g;
          rgba[o + 2] = g;
          rgba[o + 3] = alpha[i];
        }
        pixels = rgba;
        components = 4;
      } else if (components == 3) {
        final rgba = Uint8List(width * height * 4);
        for (var i = 0; i < width * height; i++) {
          final s = i * 3;
          final o = i * 4;
          rgba[o] = pixels[s];
          rgba[o + 1] = pixels[s + 1];
          rgba[o + 2] = pixels[s + 2];
          rgba[o + 3] = alpha[i];
        }
        pixels = rgba;
        components = 4;
      }
    }

    final colorType = components == 1
        ? 0
        : components == 3
        ? 2
        : 6;
    return _encodePngBytes(width, height, pixels, colorType);
  }

  static Uint8List _decodeSamples(
    Uint8List raw,
    int width,
    int height,
    int bpc,
    int components,
    List<double>? decode, {
    required bool indexed,
  }) {
    final out = Uint8List(width * height * components);
    if (width <= 0 || height <= 0 || components <= 0) return out;
    final samplesPerRow = width * components;
    final rowBytes = (samplesPerRow * bpc + 7) ~/ 8;
    final maxSample = (1 << bpc) - 1;
    final hasDecode = decode != null && decode.length >= components * 2;
    for (var row = 0; row < height; row++) {
      final rowStart = row * rowBytes;
      final outRowStart = row * samplesPerRow;
      for (var i = 0; i < samplesPerRow; i++) {
        int value;
        if (bpc == 8) {
          final idx = rowStart + i;
          value = idx < raw.length ? raw[idx] : 0;
        } else if (bpc == 16) {
          final idx = rowStart + i * 2;
          final hi = idx < raw.length ? raw[idx] : 0;
          final lo = idx + 1 < raw.length ? raw[idx + 1] : 0;
          value = (hi << 8) | lo;
        } else {
          final bitPos = i * bpc;
          final bytePos = rowStart + (bitPos >> 3);
          final bitOffset = bitPos & 7;
          final byte = bytePos < raw.length ? raw[bytePos] : 0;
          value = (byte >> (8 - bpc - bitOffset)) & maxSample;
        }
        final comp = i % components;
        int outValue;
        if (indexed) {
          outValue = value;
        } else if (hasDecode) {
          final dmin = decode[comp * 2];
          final dmax = decode[comp * 2 + 1];
          final normalized = value / maxSample;
          final mapped = dmin + normalized * (dmax - dmin);
          outValue = (mapped.clamp(0.0, 1.0) * 255.0).round();
        } else if (bpc == 8) {
          outValue = value;
        } else if (bpc == 16) {
          outValue = value >> 8;
        } else {
          outValue = (value * 255 / maxSample).round();
        }
        out[outRowStart + i] = outValue;
      }
    }
    return out;
  }

  static (Uint8List, int) _expandIndexed(
    Uint8List indices,
    PdfColorSpace colorSpace,
  ) {
    final lookup = colorSpace.lookup;
    final base = colorSpace.base ?? PdfColorSpace.deviceRGB;
    if (lookup == null) return (indices, 1);
    final baseComponents = base.components;
    if (base.isGray || baseComponents == 1) {
      final out = Uint8List(indices.length);
      for (var i = 0; i < indices.length; i++) {
        final idx = indices[i];
        out[i] = idx < lookup.length ? lookup[idx] : 0;
      }
      return (out, 1);
    }
    if (base.isCmyk || baseComponents == 4) {
      final cmyk = Uint8List(indices.length * 4);
      for (var i = 0; i < indices.length; i++) {
        final idx = indices[i] * 4;
        final o = i * 4;
        if (idx + 3 < lookup.length) {
          cmyk[o] = lookup[idx];
          cmyk[o + 1] = lookup[idx + 1];
          cmyk[o + 2] = lookup[idx + 2];
          cmyk[o + 3] = lookup[idx + 3];
        }
      }
      return (_cmykToRgb(cmyk, indices.length), 3);
    }
    // Default: RGB.
    final out = Uint8List(indices.length * 3);
    for (var i = 0; i < indices.length; i++) {
      final idx = indices[i] * 3;
      final o = i * 3;
      if (idx + 2 < lookup.length) {
        out[o] = lookup[idx];
        out[o + 1] = lookup[idx + 1];
        out[o + 2] = lookup[idx + 2];
      }
    }
    return (out, 3);
  }

  static Uint8List _cmykToRgb(Uint8List cmyk, int pixelCount) {
    final out = Uint8List(pixelCount * 3);
    for (var i = 0; i < pixelCount; i++) {
      final s = i * 4;
      final o = i * 3;
      final c = cmyk[s];
      final m = cmyk[s + 1];
      final y = cmyk[s + 2];
      final k = cmyk[s + 3];
      out[o] = ((255 - c) * (255 - k) / 255).round();
      out[o + 1] = ((255 - m) * (255 - k) / 255).round();
      out[o + 2] = ((255 - y) * (255 - k) / 255).round();
    }
    return out;
  }

  static Uint8List _takeFirstThree(
    Uint8List samples,
    int pixelCount,
    int components,
  ) {
    final out = Uint8List(pixelCount * 3);
    for (var i = 0; i < pixelCount; i++) {
      final s = i * components;
      final o = i * 3;
      out[o] = samples[s];
      out[o + 1] = samples[s + 1];
      out[o + 2] = samples[s + 2];
    }
    return out;
  }

  static Uint8List _takeFirstComponent(
    Uint8List samples,
    int pixelCount,
    int components,
  ) {
    final out = Uint8List(pixelCount);
    for (var i = 0; i < pixelCount; i++) {
      out[i] = samples[i * components];
    }
    return out;
  }

  static Uint8List _encodePngBytes(
    int width,
    int height,
    Uint8List pixels,
    int colorType,
  ) {
    final components = colorType == 0
        ? 1
        : colorType == 2
        ? 3
        : 4;
    final rowBytes = width * components;
    final scanlines = Uint8List(height * (rowBytes + 1));
    for (var y = 0; y < height; y++) {
      final dst = y * (rowBytes + 1);
      scanlines[dst] = 0; // filter: None
      final src = y * rowBytes;
      final end = src + rowBytes;
      if (end <= pixels.length) {
        scanlines.setRange(dst + 1, dst + 1 + rowBytes, pixels, src);
      } else if (src < pixels.length) {
        final available = pixels.length - src;
        scanlines.setRange(dst + 1, dst + 1 + available, pixels, src);
      }
    }
    final compressed = const ZLibEncoder().encodeBytes(scanlines, level: 6);
    final builder = BytesBuilder(copy: false);
    builder.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
    final ihdr = Uint8List(13);
    final ihdrData = ByteData.sublistView(ihdr);
    ihdrData.setUint32(0, width, Endian.big);
    ihdrData.setUint32(4, height, Endian.big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = colorType;
    ihdr[10] = 0; // compression
    ihdr[11] = 0; // filter
    ihdr[12] = 0; // interlace
    _writeChunk(builder, 'IHDR', ihdr);
    _writeChunk(builder, 'IDAT', compressed);
    _writeChunk(builder, 'IEND', Uint8List(0));
    return builder.takeBytes();
  }

  static void _writeChunk(BytesBuilder builder, String type, Uint8List data) {
    final length = ByteData(4)..setUint32(0, data.length, Endian.big);
    builder.add(length.buffer.asUint8List());
    final typeBytes = Uint8List.fromList(type.codeUnits);
    builder.add(typeBytes);
    builder.add(data);
    final crcInput = Uint8List(typeBytes.length + data.length);
    crcInput.setRange(0, typeBytes.length, typeBytes);
    crcInput.setRange(typeBytes.length, crcInput.length, data);
    final crc = ByteData(4)..setUint32(0, _crc32(crcInput), Endian.big);
    builder.add(crc.buffer.asUint8List());
  }

  static final Uint32List _crcTable = _makeCrcTable();

  static Uint32List _makeCrcTable() {
    final table = Uint32List(256);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        if ((c & 1) != 0) {
          c = 0xEDB88320 ^ (c >> 1);
        } else {
          c = c >> 1;
        }
      }
      table[n] = c;
    }
    return table;
  }

  static int _crc32(Uint8List data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  @override
  String toString() =>
      'PdfImage(page: $pageIndex, ${width}x$height, $format, bounds: $bounds)';
}
