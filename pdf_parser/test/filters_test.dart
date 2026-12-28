import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:brotli/brotli.dart';
import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/filters.dart';
import 'package:pdf_parser/src/objects.dart';
import 'package:test/test.dart';

import 'helpers.dart';

PdfStream streamWith(
  List<int> data, {
  Object? filter,
  Map<String, Object?>? parms,
}) {
  final dict = <String, Object?>{};
  if (filter != null) dict['Filter'] = filter;
  if (parms != null) dict['DecodeParms'] = parms;
  return PdfStream(dict, Uint8List.fromList(data));
}

void main() {
  group('ASCIIHexDecode', () {
    test('decodes hex with whitespace and terminator', () {
      final data = '48 65 6c 6c 6f 21>'.codeUnits;
      final decoded = decodeStreamData(
        streamWith(data, filter: 'ASCIIHexDecode'),
        (v) => v,
      );
      expect(String.fromCharCodes(decoded.data), 'Hello!');
    });

    test('pads odd digit', () {
      final decoded = decodeStreamData(
        streamWith('4>'.codeUnits, filter: 'ASCIIHexDecode'),
        (v) => v,
      );
      expect(decoded.data, [0x40]);
    });
  });

  group('ASCII85Decode', () {
    test('decodes encoded data', () {
      final original = 'Hello, PDF world!'.codeUnits;
      final encoded = encodeAscii85(original);
      final decoded = decodeStreamData(
        streamWith(encoded, filter: 'ASCII85Decode'),
        (v) => v,
      );
      expect(decoded.data, original);
    });

    test('handles z and partial groups', () {
      final original = [0, 0, 0, 0, 1, 2, 3];
      final encoded = encodeAscii85(original);
      final decoded = decodeStreamData(
        streamWith(encoded, filter: 'ASCII85Decode'),
        (v) => v,
      );
      expect(decoded.data, original);
    });
  });

  group('RunLengthDecode', () {
    test('decodes runs and literals', () {
      final original = <int>[
        ...List.filled(10, 0x41),
        ...'Hello'.codeUnits,
        ...List.filled(5, 0x42),
      ];
      final encoded = encodeRunLength(original);
      final decoded = decodeStreamData(
        streamWith(encoded, filter: 'RunLengthDecode'),
        (v) => v,
      );
      expect(decoded.data, original);
    });
  });

  group('FlateDecode', () {
    test('decodes zlib data', () {
      final original = 'Compressed content'.codeUnits;
      final compressed = const ZLibEncoder().encodeBytes(original);
      final decoded = decodeStreamData(
        streamWith(compressed, filter: 'FlateDecode'),
        (v) => v,
      );
      expect(decoded.data, original);
    });

    test('applies PNG predictors', () {
      // 2x2 RGB image, rows encoded with Sub and Up filters.
      final raw = <int>[
        1, 10, 20, 30, 10, 10, 10, // Sub
        2, 5, 5, 5, 5, 5, 5, // Up
      ];
      final compressed = const ZLibEncoder().encodeBytes(raw);
      final decoded = decodeStreamData(
        streamWith(
          compressed,
          filter: 'FlateDecode',
          parms: {
            'Predictor': 15,
            'Colors': 3,
            'BitsPerComponent': 8,
            'Columns': 2,
          },
        ),
        (v) => v,
      );
      expect(decoded.data, [10, 20, 30, 20, 30, 40, 15, 25, 35, 25, 35, 45]);
    });

    test('applies TIFF predictor', () {
      final original = <int>[10, 20, 30, 20, 30, 40, 15, 25, 35, 25, 35, 45];
      final encoded = encodeTiffPredictor(original, 3, 2, 2);
      final compressed = const ZLibEncoder().encodeBytes(encoded);
      final decoded = decodeStreamData(
        streamWith(
          compressed,
          filter: 'FlateDecode',
          parms: {
            'Predictor': 2,
            'Colors': 3,
            'BitsPerComponent': 8,
            'Columns': 2,
          },
        ),
        (v) => v,
      );
      expect(decoded.data, original);
    });
  });

  group('BrotliDecode', () {
    test('decodes brotli data', () {
      final original = 'Compressed content'.codeUnits;
      final compressed = brotli.encode(original);
      final decoded = decodeStreamData(
        streamWith(compressed, filter: 'BrotliDecode'),
        (v) => v,
      );
      expect(decoded.data, original);
    });

    test('applies PNG predictors', () {
      final raw = <int>[
        1, 10, 20, 30, 10, 10, 10, // Sub
        2, 5, 5, 5, 5, 5, 5, // Up
      ];
      final compressed = brotli.encode(raw);
      final decoded = decodeStreamData(
        streamWith(
          compressed,
          filter: 'BrotliDecode',
          parms: {
            'Predictor': 15,
            'Colors': 3,
            'BitsPerComponent': 8,
            'Columns': 2,
          },
        ),
        (v) => v,
      );
      expect(decoded.data, [10, 20, 30, 20, 30, 40, 15, 25, 35, 25, 35, 45]);
    });

    test('invalid data throws PdfFormatException', () {
      expect(
        () => decodeStreamData(
          streamWith('not brotli'.codeUnits, filter: 'BrotliDecode'),
          (v) => v,
        ),
        throwsA(isA<PdfFormatException>()),
      );
    });
  });

  group('LZWDecode', () {
    test('decodes LZW data from a sample PDF', () async {
      // The sample file's image stream uses LZWDecode. Decoding it should
      // produce a 16x16 grayscale image (256 bytes).
      final bytes = await loadAsset(
        '007-imagemagick-images/imagemagick-lzw.pdf',
      );
      // Find the stream dictionary with /LZWDecode and extract its data.
      final text = String.fromCharCodes(bytes);
      final filterIndex = text.indexOf('/LZWDecode');
      expect(filterIndex, greaterThan(0));
      final streamIndex = text.indexOf('stream', filterIndex);
      var dataStart = streamIndex + 6;
      if (bytes[dataStart] == 0x0D) dataStart++;
      if (bytes[dataStart] == 0x0A) dataStart++;
      final endIndex = text.indexOf('endstream', dataStart);
      var dataEnd = endIndex;
      while (dataEnd > dataStart &&
          (bytes[dataEnd - 1] == 0x0A || bytes[dataEnd - 1] == 0x0D)) {
        dataEnd--;
      }
      final stream = PdfStream({
        'Filter': 'LZWDecode',
      }, Uint8List.sublistView(bytes, dataStart, dataEnd));
      final decoded = decodeStreamData(stream, (v) => v);
      expect(decoded.data.length, 256);
    });
  });

  group('Filter chains', () {
    test('decodes ASCII85 then Flate', () {
      final original = 'Chained filters'.codeUnits;
      final compressed = const ZLibEncoder().encodeBytes(original);
      final encoded = encodeAscii85(compressed);
      final decoded = decodeStreamData(
        streamWith(encoded, filter: ['ASCII85Decode', 'FlateDecode']),
        (v) => v,
      );
      expect(decoded.data, original);
    });

    test('applies DecodeParms array for chained filters', () {
      final raw = <int>[1, 10, 20, 30, 10, 10, 10, 2, 5, 5, 5, 5, 5, 5];
      final compressed = const ZLibEncoder().encodeBytes(raw);
      final encoded = encodeAscii85(compressed);
      final stream = PdfStream({
        'Filter': ['ASCII85Decode', 'FlateDecode'],
        'DecodeParms': [
          null,
          {'Predictor': 15, 'Colors': 3, 'BitsPerComponent': 8, 'Columns': 2},
        ],
      }, Uint8List.fromList(encoded));
      final decoded = decodeStreamData(stream, (v) => v);
      expect(decoded.data, [10, 20, 30, 20, 30, 40, 15, 25, 35, 25, 35, 45]);
    });

    test('stops at image codec when requested', () {
      final jpeg = [0xFF, 0xD8, 0xFF, 0xD9];
      final encoded = encodeAscii85(jpeg);
      final decoded = decodeStreamData(
        streamWith(encoded, filter: ['ASCII85Decode', 'DCTDecode']),
        (v) => v,
        stopAtImageCodec: true,
      );
      expect(decoded.data, jpeg);
      expect(decoded.remainingFilters, ['DCTDecode']);
    });
  });
}
