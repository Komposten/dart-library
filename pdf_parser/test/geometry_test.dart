import 'package:pdf_parser/pdf_parser.dart';
import 'package:test/test.dart';

void main() {
  group('PdfRect', () {
    test('dimensions and union', () {
      const a = PdfRect(10, 20, 30, 50);
      expect(a.width, 20);
      expect(a.height, 30);
      expect(a.isEmpty, isFalse);
      const b = PdfRect(25, 10, 40, 35);
      final u = a.union(b);
      expect(u, const PdfRect(10, 10, 40, 50));
      expect(u.contains(25, 25), isTrue);
      expect(u.contains(0, 0), isFalse);
    });

    test('fromXYWH', () {
      final r = PdfRect.fromXYWH(5, 6, 7, 8);
      expect(r, const PdfRect(5, 6, 12, 14));
    });

    test('empty rect', () {
      const r = PdfRect(10, 10, 10, 20);
      expect(r.isEmpty, isTrue);
    });
  });

  group('PdfColor', () {
    test('rgb, gray, cmyk', () {
      expect(PdfColor.fromRgb(1, 0, 0), const PdfColor(255, 0, 0));
      expect(PdfColor.fromGray(0.5), const PdfColor(128, 128, 128));
      expect(PdfColor.fromCmyk(0, 1, 1, 0), const PdfColor(255, 0, 0));
      expect(PdfColor.fromCmyk(0, 0, 0, 1), const PdfColor(0, 0, 0));
      expect(PdfColor.black.toHex(), '#000000');
      expect(PdfColor.white.toHex(), '#ffffff');
    });

    test('clamps values', () {
      expect(PdfColor.fromRgb(-1, 2, 0.5), const PdfColor(0, 255, 128));
    });
  });

  group('PdfSize', () {
    test('equality', () {
      expect(const PdfSize(10, 20), const PdfSize(10, 20));
      expect(const PdfSize(10, 20) == const PdfSize(20, 10), isFalse);
    });
  });
}
