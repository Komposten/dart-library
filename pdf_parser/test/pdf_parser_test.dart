import 'package:pdf_parser/pdf_parser.dart';
import 'package:test/test.dart';

import 'helpers.dart';

List<PdfTextLine> textLines(Iterable<PdfElement> elements) =>
    elements.whereType<PdfTextLine>().toList();

List<PdfImage> images(Iterable<PdfElement> elements) =>
    elements.whereType<PdfImage>().toList();

String allText(Iterable<PdfElement> elements) =>
    textLines(elements).map((line) => line.text).join('\n');

void main() {
  group('basic text extraction', () {
    test('minimal document', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('001-trivial/minimal-document.pdf'),
      );
      expect(extractor.pageCount, 1);
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, hasLength(9));
      expect(lines.first.text, startsWith('Lorem ipsum dolor sit amet'));
      expect(lines.first.fontName, contains('CMR10'));
      expect(lines.first.fontSize, closeTo(10.91, 0.1));
      expect(lines.first.bold, isFalse);
      expect(lines.first.italic, isFalse);
      expect(lines.first.pageIndex, 0);
      expect(lines.first.pageNumber, 1);
      expect(lines.first.bounds.width, greaterThan(0));
      expect(lines.first.bounds.height, greaterThan(0));
      expect(lines.first.spans, isNotEmpty);
      expect(lines.first.spans.first.text, lines.first.text);
      expect(images(elements), isEmpty);
    });

    test('libreoffice writer document', () {
      final extractor = PdfExtractor.fromFile(
        assetPath(
          '002-trivial-libre-office-writer/002-trivial-libre-office-writer.pdf',
        ),
      );
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, hasLength(7));
      expect(lines.first.text, startsWith('Lorem ipsum dolor sit amet'));
      expect(lines.first.fontName, contains('DejaVuSans'));
      expect(lines.first.fontSize, closeTo(10.0, 0.01));
    });

    test('four page document', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('004-pdflatex-4-pages/pdflatex-4-pages.pdf'),
      );
      expect(extractor.pageCount, 4);
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, isNotEmpty);
      expect(lines.map((l) => l.pageIndex).toSet(), {0, 1, 2, 3});
      expect(allText(elements), contains('Hello, here is some text'));
    });

    test('bold and italic style detection', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('011-google-doc-document/google-doc-document.pdf'),
      );
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      final boldLine = lines.firstWhere(
        (l) => l.text.contains('Continent Asia'),
      );
      expect(boldLine.bold, isTrue);
      expect(boldLine.fontName, contains('Arial-BoldMT'));
      final regularLine = lines.firstWhere((l) => l.text.contains('Europe'));
      expect(regularLine.bold, isFalse);
      expect(regularLine.fontName, contains('ArialMT'));
      expect(images(elements), hasLength(1));
      final image = images(elements).first;
      expect(image.width, 128);
      expect(image.height, 128);
      expect(image.format, PdfImageFormat.png);
    });

    test('pdfkit document', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('022-pdfkit/pdfkit.pdf'),
      );
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, hasLength(3));
      expect(lines.first.text, 'Header');
      expect(lines.first.bold, isTrue);
      expect(lines.first.fontName, contains('DejaVuSans-Bold'));
    });

    test('pdfa document', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('021-pdfa/crazyones-pdfa.pdf'),
      );
      final elements = extractor.extract().toList();
      expect(allText(elements), contains('The Crazy Ones'));
      expect(allText(elements), contains('crazy ones'));
    });

    test('tagged pdf with form xobject', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('030-tagged-pdf/tagged.pdf'),
      );
      expect(extractor.pageCount, 3);
      final elements = extractor.extract().toList();
      expect(
        allText(elements),
        contains('This text is drawn by a form XObject.'),
      );
      expect(images(elements), hasLength(1));
      expect(images(elements).first.width, 4);
      expect(images(elements).first.height, 2);
    });

    test('nested page tree', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Nested) Tj ET'.codeUnits,
      );
      final intermediate = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $intermediate 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content 0 R >>',
      );
      final rootPages = builder.reserveObject();
      builder.setObject(
        intermediate,
        '<< /Type /Pages /Parent $rootPages 0 R /Kids [$page 0 R] /Count 1 >>',
      );
      builder.setObject(
        rootPages,
        '<< /Type /Pages /Kids [$intermediate 0 R] /Count 1 >>',
      );
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $rootPages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      expect(extractor.pageCount, 1);
      expect(allText(extractor.extract()), 'Nested');
    });

    test('multiple content streams are concatenated', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final c1 = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Hello '.codeUnits,
      );
      final c2 = builder.addStream('', 'World) Tj ET'.codeUnits);
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> '
        '/Contents [$c1 0 R $c2 0 R] >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      expect(allText(extractor.extract()), 'Hello World');
    });

    test('text field appearances', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('035-text-field-appearances/text-field-appearances.pdf'),
      );
      expect(extractor.pageCount, 3);
      final elements = extractor.extract().toList();
      expect(allText(elements), contains('plain: no further entries'));
    });
  });

  group('encrypted pdf', () {
    test('throws PdfEncryptedException', () {
      expect(
        () => PdfExtractor.fromFile(
          assetPath(
            '005-libreoffice-writer-password/libreoffice-writer-password.pdf',
          ),
        ),
        throwsA(isA<PdfEncryptedException>()),
      );
    });
  });

  group('images and filters', () {
    test('ASCII85 image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('007-imagemagick-images/imagemagick-ASCII85Decode.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(1));
      expect(imgs.first.width, 16);
      expect(imgs.first.height, 16);
      expect(imgs.first.format, PdfImageFormat.png);
      final png = decodePng(imgs.first.bytes);
      expect(png.width, 16);
      expect(png.height, 16);
    });

    test('LZW image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('007-imagemagick-images/imagemagick-lzw.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(1));
      expect(imgs.first.format, PdfImageFormat.png);
      final png = decodePng(imgs.first.bytes);
      expect(png.width, 16);
      expect(png.height, 16);
    });

    test('CCITT image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('007-imagemagick-images/imagemagick-CCITTFaxDecode.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(1));
      expect(imgs.first.format, PdfImageFormat.ccitt);
      expect(imgs.first.width, 16);
      expect(imgs.first.height, 16);
      expect(imgs.first.bytes, isNotEmpty);
    });

    test('imagemagick multi-page images', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('007-imagemagick-images/imagemagick-images.pdf'),
      );
      expect(extractor.pageCount, 6);
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(6));
      expect(imgs.where((i) => i.format == PdfImageFormat.jpeg), hasLength(1));
      expect(imgs.where((i) => i.format == PdfImageFormat.png), hasLength(5));
    });

    test('inline image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('008-reportlab-inline-image/inline-image.pdf'),
      );
      final elements = extractor.extract().toList();
      expect(allText(elements), 'Test');
      final imgs = images(elements);
      expect(imgs, hasLength(1));
      expect(imgs.first.width, 16);
      expect(imgs.first.height, 16);
      expect(imgs.first.format, PdfImageFormat.png);
      final png = decodePng(imgs.first.bytes);
      expect(png.width, 16);
      expect(png.height, 16);
    });

    test('grayscale indexed image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('019-grayscale-image/grayscale-image.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(1));
      expect(imgs.first.width, 324);
      expect(imgs.first.height, 450);
      expect(imgs.first.colorSpace.type, PdfColorSpaceType.indexed);
      final png = decodePng(imgs.first.bytes);
      expect(png.width, 324);
      expect(png.height, 450);
      expect(png.colorType, 0);
    });

    test('CMYK indexed image', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('023-cmyk-image/cmyk-image.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(1));
      expect(imgs.first.width, 756);
      expect(imgs.first.height, 1008);
      final png = decodePng(imgs.first.bytes);
      expect(png.width, 756);
      expect(png.height, 1008);
      expect(png.colorType, 2);
    });

    test('PNG predictors produce identical images', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('031-png-predictors/png-predictors.pdf'),
      );
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(2));
      expect(imgs[0].width, 256);
      expect(imgs[0].height, 250);
      expect(imgs[0].bytes, imgs[1].bytes);
      final png = decodePng(imgs[0].bytes);
      expect(png.width, 256);
      expect(png.height, 250);
      expect(png.colorType, 2);
    });

    test('low bit depth PNG predictors', () {
      final extractor = PdfExtractor.fromFile(
        assetPath(
          '032-png-predictors-low-bit-depth/png-predictors-low-bit-depth.pdf',
        ),
      );
      expect(extractor.pageCount, 3);
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(6));
      for (var page = 0; page < 3; page++) {
        final a = imgs[page * 2];
        final b = imgs[page * 2 + 1];
        expect(a.width, 256);
        expect(a.height, 250);
        expect(a.bitsPerComponent, [1, 2, 4][page]);
        expect(a.bytes, b.bytes);
        final png = decodePng(a.bytes);
        expect(png.width, 256);
        expect(png.height, 250);
        expect(png.colorType, 0);
      }
    });

    test('brotli image falls back to raw bytes', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('033-brotli-predictors/brotli-predictors.pdf'),
      );
      final elements = extractor.extract().toList();
      final imgs = images(elements);
      expect(imgs, hasLength(2));
      expect(imgs.first.format, PdfImageFormat.png);
      expect(imgs.last.format, PdfImageFormat.raw);
      expect(imgs.last.bytes, isNotEmpty);
      expect(allText(elements), contains('Brotli'));
    });

    test('image references deduplication', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('028-image-references-deduplication/wrong-references.pdf'),
      );
      expect(extractor.pageCount, 3);
      final imgs = images(extractor.extract());
      expect(imgs, hasLength(2));
    });
  });

  group('rotation, crop box and page size', () {
    test('cropped rotated scaled pages', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('027-cropped-rotated-scaled/cropped-rotated-scaled.pdf'),
      );
      expect(extractor.pageCount, 4);
      expect(extractor.pageSize(0), const PdfSize(384, 504));
      expect(extractor.pageSize(1), const PdfSize(378, 288));
      expect(extractor.pageSize(2), const PdfSize(352, 294));
      expect(extractor.pageSize(3), const PdfSize(546, 352));
      final elements = extractor.extract().toList();
      expect(allText(elements), contains('top left'));
      expect(allText(elements), contains('bottom right'));
    });

    test('inherited page attributes from Pages node', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 10 Td (Inherited) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /Contents $content 0 R >>',
      );
      builder.setObject(
        pages,
        '<< /Type /Pages /Kids [$page 0 R] /Count 1 '
        '/MediaBox [0 0 200 100] /Rotate 90 '
        '/Resources << /Font << /F1 $font 0 R >> >> >>',
      );
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      expect(extractor.pageSize(0), const PdfSize(100, 200));
      expect(allText(extractor.extract()), 'Inherited');
    });

    test('UserUnit scales page size and bounds', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 10 Td (Scaled) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 100 100] '
        '/UserUnit 2 /Resources << /Font << /F1 $font 0 R >> >> '
        '/Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      expect(extractor.pageSize(0), const PdfSize(200, 200));
      final line = textLines(extractor.extract()).first;
      expect(line.bounds.left, closeTo(20, 0.01));
      expect(line.bounds.top, closeTo(160.8, 0.1));
    });

    test('rotated arabic pages', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('015-arabic/habibi-rotated.pdf'),
      );
      expect(extractor.pageCount, 4);
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, hasLength(4));
      for (final line in lines) {
        expect(line.text, contains('habibi'));
        expect(line.text, contains('حَبيبي'));
      }
    });

    test('arabic text with combining marks', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('015-arabic/habibi.pdf'),
      );
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(lines, hasLength(1));
      expect(lines.first.text, contains('حَبيبي habibi حَبيبي'));
    });
  });

  group('multicolumn and built-in Type1 encoding', () {
    test('extracts text and bold heading', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('026-latex-multicolumn/multicolumn.pdf'),
      );
      expect(extractor.pageCount, 3);
      final elements = extractor.extract().toList();
      final lines = textLines(elements);
      expect(
        allText(elements),
        contains('Two-Column Document with Lorem Ipsum'),
      );
      final abstract = lines.firstWhere((l) => l.text == 'Abstract');
      expect(abstract.bold, isTrue);
      expect(allText(elements), contains('filled'));
      expect(allText(elements), contains('Lorem ipsum dolor sit amet'));
    });
  });

  group('page ranges and API', () {
    test('extract page range is inclusive', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('004-pdflatex-4-pages/pdflatex-4-pages.pdf'),
      );
      final elements = extractor.extract(fromPage: 1, toPage: 2).toList();
      final pages = elements.map((e) => e.pageIndex).toSet();
      expect(pages, {1, 2});
    });

    test('extractPage extracts a single page', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('004-pdflatex-4-pages/pdflatex-4-pages.pdf'),
      );
      final elements = extractor.extractPage(3).toList();
      expect(elements, isNotEmpty);
      expect(elements.every((e) => e.pageIndex == 3), isTrue);
    });

    test('toPage greater than page count is clamped', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('004-pdflatex-4-pages/pdflatex-4-pages.pdf'),
      );
      final elements = extractor.extract(fromPage: 2, toPage: 99).toList();
      expect(elements.map((e) => e.pageIndex).toSet(), {2, 3});
    });

    test('invalid ranges throw RangeError', () {
      final extractor = PdfExtractor.fromFile(
        assetPath('004-pdflatex-4-pages/pdflatex-4-pages.pdf'),
      );
      expect(() => extractor.extract(fromPage: -1).toList(), throwsRangeError);
      expect(() => extractor.extract(fromPage: 4).toList(), throwsRangeError);
      expect(
        () => extractor.extract(fromPage: 2, toPage: 1).toList(),
        throwsRangeError,
      );
      expect(() => extractor.extractPage(4).toList(), throwsRangeError);
      expect(() => extractor.pageSize(4), throwsRangeError);
    });

    test('extraction is lazy per page', () {
      // Page 0 is valid; page 1 uses an unsupported content stream filter.
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content0 = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Page one) Tj ET'.codeUnits,
        flate: true,
      );
      final content1 = builder.addStream(
        '/Filter /BrotliDecode',
        'BT /F1 12 Tf 10 100 Td (Page two) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page0 = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content0 0 R >>',
      );
      final page1 = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content1 0 R >>',
      );
      builder.setObject(
        pages,
        '<< /Type /Pages /Kids [$page0 0 R $page1 0 R] /Count 2 >>',
      );
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final pdf = builder.build(root: catalog);
      final extractor = PdfExtractor.fromBytes(pdf);
      expect(extractor.pageCount, 2);
      // Only page 0 is parsed.
      final first = extractor.extract(fromPage: 0, toPage: 0).toList();
      expect(allText(first), 'Page one');
      // Parsing page 1 throws.
      expect(
        () => extractor.extractPage(1).toList(),
        throwsA(isA<PdfUnsupportedException>()),
      );
    });
  });

  group('xref fallback and incremental updates', () {
    test('reconstructs objects when startxref is broken', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Recovered) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final pdf = corruptStartXref(builder.build(root: catalog));
      final extractor = PdfExtractor.fromBytes(pdf);
      expect(extractor.pageCount, 1);
      expect(allText(extractor.extract()), 'Recovered');
    });

    test('uses updated objects from incremental update', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Old text) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 200 200] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final base = builder.build(root: catalog);
      final updatedBody = PdfBuilder.streamBody(
        '',
        'BT /F1 12 Tf 10 100 Td (New text) Tj ET'.codeUnits,
      );
      final updated = appendIncrementalUpdate(
        base,
        {content: updatedBody},
        root: catalog,
        size: builder.objectCount + 1,
      );
      final extractor = PdfExtractor.fromBytes(updated);
      expect(allText(extractor.extract()), 'New text');
    });
  });
}
