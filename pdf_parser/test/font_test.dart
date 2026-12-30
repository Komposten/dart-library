import 'package:pdf_parser/pdf_parser.dart';
import 'package:test/test.dart';

import 'helpers.dart';

PdfExtractor singlePagePdf({
  required int Function(PdfBuilder builder) addFont,
  required String content,
  String extraResources = '',
}) {
  final builder = PdfBuilder();
  final font = addFont(builder);
  final contentNum = builder.addStream('', content.codeUnits);
  final pages = builder.reserveObject();
  final page = builder.addObject(
    '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
    '/Resources << /Font << /F1 $font 0 R >> $extraResources >> '
    '/Contents $contentNum 0 R >>',
  );
  builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
  final catalog = builder.addObject('<< /Type /Catalog /Pages $pages 0 R >>');
  return PdfExtractor.fromBytes(builder.build(root: catalog));
}

List<PdfTextLine> linesOf(PdfExtractor extractor) =>
    extractor.extract().whereType<PdfTextLine>().toList();

void main() {
  group('simple font encodings', () {
    test('Differences array', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
          '/Encoding << /BaseEncoding /WinAnsiEncoding '
          '/Differences [1 /fi /Euro] >> >>',
        ),
        content: 'BT /F1 12 Tf 10 100 Td <0102> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines, hasLength(1));
      expect(lines.first.text, 'fi€');
    });

    test('WinAnsiEncoding Swedish characters', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
          '/Encoding /WinAnsiEncoding >>',
        ),
        content: 'BT /F1 12 Tf 10 100 Td <E5E4F6> Tj ET',
      );
      expect(linesOf(extractor).first.text, 'åäö');
    });

    test('MacRomanEncoding', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
          '/Encoding /MacRomanEncoding >>',
        ),
        content: 'BT /F1 12 Tf 10 100 Td <8EA5> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines.first.text, 'é•');
    });

    test('Type1 built-in encoding', () {
      final extractor = singlePagePdf(
        addFont: (b) {
          final fontFile = b.addStream('', makeType1FontProgram());
          final descriptor = b.addObject(
            '<< /Type /FontDescriptor /FontName /Fake /Flags 32 '
            '/FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 800 '
            '/Descent -200 /CapHeight 700 /StemV 80 '
            '/FontFile $fontFile 0 R >>',
          );
          return b.addObject(
            '<< /Type /Font /Subtype /Type1 /BaseFont /Fake '
            '/FontDescriptor $descriptor 0 R >>',
          );
        },
        content: 'BT /F1 12 Tf 10 100 Td <0C41> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines.first.text, 'fiA');
    });
  });

  group('Type0 fonts', () {
    test('Identity-H with ToUnicode', () {
      final extractor = singlePagePdf(
        addFont: (b) {
          final descriptor = b.addObject(
            '<< /Type /FontDescriptor /FontName /TestCJK /Flags 4 '
            '/FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 880 '
            '/Descent -120 /CapHeight 700 /StemV 80 >>',
          );
          final cidFont = b.addObject(
            '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /TestCJK '
            '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
            '/Supplement 0 >> /FontDescriptor $descriptor 0 R '
            '/DW 1000 /W [1 [500 600]] >>',
          );
          final toUnicode = b.addStream(
            '',
            '''/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /Test def
/CMapType 2 def
1 begincodespacerange
<0000> <FFFF>
endcodespacerange
2 beginbfchar
<0001> <4E2D>
<0002> <6587>
endbfchar
endcmap
CMapName currentdict /CMap defineresource pop
end
end
'''
                .codeUnits,
          );
          return b.addObject(
            '<< /Type /Font /Subtype /Type0 /BaseFont /TestCJK '
            '/Encoding /Identity-H /DescendantFonts [$cidFont 0 R] '
            '/ToUnicode $toUnicode 0 R >>',
          );
        },
        content: 'BT /F1 12 Tf 10 100 Td <00010002> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines, hasLength(1));
      expect(lines.first.text, '中文');
      expect(lines.first.fontSize, 12);
      // Widths 500 + 600 at 12pt = 13.2pt.
      expect(lines.first.bounds.width, closeTo(13.2, 0.2));
    });

    test('UCS2 predefined CMap', () {
      final extractor = singlePagePdf(
        addFont: (b) {
          final descriptor = b.addObject(
            '<< /Type /FontDescriptor /FontName /TestUCS2 /Flags 4 '
            '/FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 880 '
            '/Descent -120 /CapHeight 700 /StemV 80 >>',
          );
          final cidFont = b.addObject(
            '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /TestUCS2 '
            '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
            '/Supplement 0 >> /FontDescriptor $descriptor 0 R /DW 1000 >>',
          );
          return b.addObject(
            '<< /Type /Font /Subtype /Type0 /BaseFont /TestUCS2 '
            '/Encoding /UniGB-UCS2-H /DescendantFonts [$cidFont 0 R] >>',
          );
        },
        content: 'BT /F1 12 Tf 10 100 Td <4E2D6587> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines.first.text, '中文');
    });

    test('TrueType cmap fallback without ToUnicode', () {
      final extractor = singlePagePdf(
        addFont: (b) {
          final fontFile = b.addStream('', makeFakeTrueTypeFont());
          final descriptor = b.addObject(
            '<< /Type /FontDescriptor /FontName /TestTT /Flags 4 '
            '/FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 800 '
            '/Descent -200 /CapHeight 700 /StemV 80 '
            '/FontFile2 $fontFile 0 R >>',
          );
          final cidFont = b.addObject(
            '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /TestTT '
            '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) '
            '/Supplement 0 >> /FontDescriptor $descriptor 0 R '
            '/DW 1000 /CIDToGIDMap /Identity >>',
          );
          return b.addObject(
            '<< /Type /Font /Subtype /Type0 /BaseFont /TestTT '
            '/Encoding /Identity-H /DescendantFonts [$cidFont 0 R] >>',
          );
        },
        content: 'BT /F1 12 Tf 10 100 Td <0001> Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines.first.text, 'A');
    });
  });

  group('styles and spans', () {
    test('mixed styles on one line produce multiple spans', () {
      final builder = PdfBuilder();
      final regular = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final bold = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Hello ) Tj /F2 12 Tf (World) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
        '/Resources << /Font << /F1 $regular 0 R /F2 $bold 0 R >> >> '
        '/Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      final lines = linesOf(extractor);
      expect(lines, hasLength(1));
      final line = lines.first;
      expect(line.text, 'Hello World');
      expect(line.spans, hasLength(2));
      expect(line.spans[0].text, 'Hello ');
      expect(line.spans[0].style.bold, isFalse);
      expect(line.spans[1].text, 'World');
      expect(line.spans[1].style.bold, isTrue);
      expect(line.bold, isFalse); // first span style
    });

    test('bold, italic, monospace and serif detection', () {
      final builder = PdfBuilder();
      final bold = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
      );
      final italic = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Oblique >>',
      );
      final mono = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>',
      );
      final serif = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /TimesNewRomanPSMT >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 250 Td (Bold) Tj ET '
                'BT /F2 12 Tf 10 200 Td (Italic) Tj ET '
                'BT /F3 12 Tf 10 150 Td (Mono) Tj ET '
                'BT /F4 12 Tf 10 100 Td (Serif) Tj ET'
            .codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
        '/Resources << /Font << /F1 $bold 0 R /F2 $italic 0 R '
        '/F3 $mono 0 R /F4 $serif 0 R >> >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      final lines = linesOf(extractor);
      expect(lines, hasLength(4));
      expect(lines[0].bold, isTrue);
      expect(lines[1].italic, isTrue);
      expect(lines[2].monospace, isTrue);
      expect(lines[3].serif, isTrue);
      expect(lines[3].fontFamily, 'Times New Roman');
    });

    test('style suffix is stripped from font name and exposed as metadata', () {
      final builder = PdfBuilder();
      final plain = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final regular = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Regular >>',
      );
      final bold = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
      );
      final italic = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Italic >>',
      );
      final boldItalic = builder.addObject(
        '<< /Type /Font /Subtype /Type1 '
        '/BaseFont /ABCDEF+Helvetica-BoldItalic >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 250 Td (Plain) Tj ET '
                'BT /F2 12 Tf 10 200 Td (Regular) Tj ET '
                'BT /F3 12 Tf 10 150 Td (Bold) Tj ET '
                'BT /F4 12 Tf 10 100 Td (Italic) Tj ET '
                'BT /F5 12 Tf 10 50 Td (BoldItalic) Tj ET'
            .codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
        '/Resources << /Font << /F1 $plain 0 R /F2 $regular 0 R '
        '/F3 $bold 0 R /F4 $italic 0 R /F5 $boldItalic 0 R >> >> '
        '/Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      final lines = linesOf(extractor);
      expect(lines, hasLength(5));

      expect(lines[0].fontName, 'Helvetica');
      expect(lines[0].fontStyle, isNull);

      expect(lines[1].fontName, 'Helvetica');
      expect(lines[1].fontStyle, 'Regular');
      expect(lines[1].bold, isFalse);
      expect(lines[1].italic, isFalse);

      expect(lines[2].fontName, 'Helvetica');
      expect(lines[2].fontStyle, 'Bold');
      expect(lines[2].bold, isTrue);

      expect(lines[3].fontName, 'Helvetica');
      expect(lines[3].fontStyle, 'Italic');
      expect(lines[3].italic, isTrue);

      expect(lines[4].fontName, 'ABCDEF+Helvetica');
      expect(lines[4].fontStyle, 'BoldItalic');
      expect(lines[4].bold, isTrue);
      expect(lines[4].italic, isTrue);
    });

    test('descriptor flags for bold and italic', () {
      final builder = PdfBuilder();
      final descriptor = builder.addObject(
        '<< /Type /FontDescriptor /FontName /Fake /Flags 262208 '
        '/FontBBox [0 0 1000 1000] /ItalicAngle -12 /Ascent 800 '
        '/Descent -200 /CapHeight 700 /StemV 80 >>',
      );
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Fake '
        '/FontDescriptor $descriptor 0 R >>',
      );
      final content = builder.addStream(
        '',
        'BT /F1 12 Tf 10 100 Td (Styled) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
        '/Resources << /Font << /F1 $font 0 R >> >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      final line = linesOf(extractor).first;
      expect(line.bold, isTrue);
      expect(line.italic, isTrue);
    });

    test('ExtGState /Font sets font and size', () {
      final builder = PdfBuilder();
      final font = builder.addObject(
        '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
      );
      final gs = builder.addObject(
        '<< /Type /ExtGState /Font [$font 0 R 14] >>',
      );
      final content = builder.addStream(
        '',
        'BT /GS1 gs 10 100 Td (ExtGState) Tj ET'.codeUnits,
      );
      final pages = builder.reserveObject();
      final page = builder.addObject(
        '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
        '/Resources << /Font << /F1 $font 0 R >> '
        '/ExtGState << /GS1 $gs 0 R >> >> /Contents $content 0 R >>',
      );
      builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
      final catalog = builder.addObject(
        '<< /Type /Catalog /Pages $pages 0 R >>',
      );
      final extractor = PdfExtractor.fromBytes(builder.build(root: catalog));
      final line = linesOf(extractor).first;
      expect(line.text, 'ExtGState');
      expect(line.fontSize, 14);
    });

    test('effective font size from text matrix', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content: 'BT /F1 1 Tf 12 0 0 12 10 100 Tm (Scaled) Tj ET',
      );
      final line = linesOf(extractor).first;
      expect(line.fontSize, closeTo(12, 0.01));
    });
  });

  group('colors and text state', () {
    test('RGB, gray and CMYK fill colors', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content:
            'BT /F1 12 Tf 10 250 Td 1 0 0 rg (Red) Tj ET '
            'BT /F1 12 Tf 10 200 Td 0.5 g (Gray) Tj ET '
            'BT /F1 12 Tf 10 150 Td 0 1 1 0 k (CmykRed) Tj ET '
            'BT /F1 12 Tf 10 100 Td /DeviceRGB cs 0 0 1 sc (Blue) Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines, hasLength(4));
      expect(lines[0].color, const PdfColor(255, 0, 0));
      expect(lines[1].color, const PdfColor(128, 128, 128));
      expect(lines[2].color, const PdfColor(255, 0, 0));
      expect(lines[3].color, const PdfColor(0, 0, 255));
    });

    test("quote and double-quote operators", () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content:
            "BT /F1 12 Tf 14 TL 10 250 Td (Line1) Tj (Line2) ' "
            '1 2 (Line3) " ET',
      );
      final lines = linesOf(extractor);
      expect(lines, hasLength(3));
      expect(lines[0].text, 'Line1');
      expect(lines[1].text, 'Line2');
      expect(lines[2].text, 'Line3');
      expect(lines[2].style.wordSpacing, 1);
      expect(lines[2].style.characterSpacing, 2);
    });

    test('horizontal scaling, character spacing and word spacing', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content: 'BT /F1 12 Tf 50 Tz 2 Tc 3 Tw 10 100 Td (A B) Tj ET',
      );
      final line = linesOf(extractor).first;
      expect(line.style.horizontalScale, 0.5);
      expect(line.style.characterSpacing, 2);
      expect(line.style.wordSpacing, 3);
    });

    test('text rise shifts bounds', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content:
            'BT /F1 12 Tf 10 100 Td (Normal) Tj ET '
            'BT /F1 12 Tf 5 Ts 10 100 Td (Raised) Tj ET',
      );
      final lines = linesOf(extractor);
      expect(lines, hasLength(2));
      expect(lines[1].bounds.top, closeTo(lines[0].bounds.top - 5, 0.01));
      expect(lines[1].bounds.bottom, closeTo(lines[0].bounds.bottom - 5, 0.01));
    });

    test('invisible text rendering mode is still extracted', () {
      final extractor = singlePagePdf(
        addFont: (b) => b.addObject(
          '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
        ),
        content: 'BT /F1 12 Tf 3 Tr 10 100 Td (Invisible) Tj ET',
      );
      final line = linesOf(extractor).first;
      expect(line.text, 'Invisible');
      expect(line.renderingMode, 3);
    });
  });
}
