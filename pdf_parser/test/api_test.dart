import 'dart:typed_data';

import 'package:pdf_parser/pdf_parser.dart';
import 'package:test/test.dart';

import 'helpers.dart';

PdfExtractor simplePdf(
  String text, {
  PdfTextBoundsMode textBoundsMode = PdfTextBoundsMode.ascentDescent,
  String fontDict = '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
}) {
  final builder = PdfBuilder();
  final font = builder.addObject(fontDict);
  final content = builder.addStream(
    '',
    'BT /F1 12 Tf 10 100 Td ($text) Tj ET'.codeUnits,
  );
  final pages = builder.reserveObject();
  final page = builder.addObject(
    '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
    '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content 0 R >>',
  );
  builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
  final catalog = builder.addObject('<< /Type /Catalog /Pages $pages 0 R >>');
  return PdfExtractor.fromBytes(
    builder.build(root: catalog),
    textBoundsMode: textBoundsMode,
  );
}

void main() {
  group('PdfExtractor', () {
    test('fromBytes and page metadata', () {
      final extractor = simplePdf('Hello');
      expect(extractor.pageCount, 1);
      expect(extractor.pageSize(0), const PdfSize(200, 200));
      final elements = extractor.extract().toList();
      expect(elements, hasLength(1));
      final line = elements.first as PdfTextLine;
      expect(line.text, 'Hello');
      expect(line.pageIndex, 0);
      expect(line.pageNumber, 1);
      expect(line.fontName, 'Helvetica');
      expect(line.fontFamily, 'Helvetica');
      expect(line.fontSize, 12);
      expect(line.bold, isFalse);
      expect(line.italic, isFalse);
      expect(line.color, PdfColor.black);
      expect(line.renderingMode, 0);
    });

    test('textBoundsMode controls text bounding boxes', () {
      final ascentDescent = simplePdf(
        'Hello',
        fontDict: '<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>',
      );
      final ascentLine = ascentDescent
          .extract()
          .whereType<PdfTextLine>()
          .single;
      expect(ascentLine.bounds.top, closeTo(200 - 100 - 0.683 * 12, 0.001));
      expect(ascentLine.bounds.bottom, closeTo(200 - 100 + 0.217 * 12, 0.001));

      final baseline = simplePdf(
        'Hello',
        textBoundsMode: PdfTextBoundsMode.baselineFontHeight,
        fontDict: '<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>',
      );
      final baselineLine = baseline.extract().whereType<PdfTextLine>().single;
      expect(baselineLine.bounds.top, closeTo(200 - 100 - 12, 0.001));
      expect(baselineLine.bounds.bottom, closeTo(200 - 100, 0.001));
    });

    test('extract returns a lazy iterable', () {
      final extractor = simplePdf('Hello');
      final iterable = extractor.extract();
      expect(iterable, isA<Iterable<PdfElement>>());
      final iterator = iterable.iterator;
      expect(iterator.moveNext(), isTrue);
      expect((iterator.current as PdfTextLine).text, 'Hello');
      expect(iterator.moveNext(), isFalse);
    });

    test('extractPage and extract ranges', () async {
      final extractor = await loadExtractor(
        '004-pdflatex-4-pages/pdflatex-4-pages.pdf',
      );
      expect(extractor.extractPage(0).every((e) => e.pageIndex == 0), isTrue);
      expect(
        extractor
            .extract(fromPage: 1, toPage: 1)
            .every((e) => e.pageIndex == 1),
        isTrue,
      );
      expect(
        extractor.extract(fromPage: 3).every((e) => e.pageIndex == 3),
        isTrue,
      );
    });

    test('invalid PDF bytes throw PdfFormatException', () {
      expect(
        () => PdfExtractor.fromBytes(Uint8List(0)),
        throwsA(isA<PdfFormatException>()),
      );
      expect(
        () => PdfExtractor.fromBytes(Uint8List.fromList('not a pdf'.codeUnits)),
        throwsA(isA<PdfFormatException>()),
      );
    });

    test('unsupported content stream filter throws', () {
      final builder = PdfBuilder();
      final content = builder.addStream(
        '/Filter /FooDecode',
        'BT /F1 12 Tf 10 100 Td (Text) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      expect(
        () => extractor.extract().toList(),
        throwsA(isA<PdfUnsupportedException>()),
      );
    });
  });

  group('PdfTextLine', () {
    test('rejects an empty span list', () {
      expect(
        () => PdfTextLine(
          pageIndex: 0,
          bounds: const PdfRect(0, 0, 10, 10),
          spans: const [],
        ),
        throwsArgumentError,
      );
    });
  });

  group('PdfImage', () {
    test('bytes are cached and rawBytes are available', () async {
      final extractor = await loadExtractor(
        '003-pdflatex-image/pdflatex-image.pdf',
      );
      final image = extractor.extract().whereType<PdfImage>().first;
      expect(image.format, PdfImageFormat.jpeg);
      expect(image.width, 300);
      expect(image.height, 200);
      expect(image.bytes, same(image.bytes));
      expect(image.rawBytes, image.bytes);
      expect(image.filters, contains('DCTDecode'));
      expect(image.name, isNotNull);
      expect(image.bounds.width, closeTo(300, 0.1));
      expect(image.bounds.height, closeTo(200, 0.1));
    });

    test('PNG bytes are cached and valid', () async {
      final extractor = await loadExtractor(
        '008-reportlab-inline-image/inline-image.pdf',
      );
      final image = extractor.extract().whereType<PdfImage>().first;
      expect(image.format, PdfImageFormat.png);
      expect(image.bytes, same(image.bytes));
      final png = decodePng(image.bytes);
      expect(png.width, 16);
      expect(png.height, 16);
    });

    test('smask bytes are cached', () async {
      final extractor = await loadExtractor('023-cmyk-image/cmyk-image.pdf');
      final image = extractor.extract().whereType<PdfImage>().first;
      // This image has no SMask.
      expect(image.smaskBytes, isNull);
    });
  });
}
