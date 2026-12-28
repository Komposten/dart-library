import 'package:archive/archive.dart';
import 'package:pdf_parser/pdf_parser.dart';
import 'package:test/test.dart';

import 'helpers.dart';

PdfExtractor imagePdf({
  required int Function(PdfBuilder builder) addImage,
  String content = 'q 100 0 0 100 10 10 cm /Im1 Do Q',
}) {
  final builder = PdfBuilder();
  final image = addImage(builder);
  final contentNum = builder.addStream('', content.codeUnits);
  final pages = builder.reserveObject();
  final page = builder.addObject(
    '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
    '/Resources << /XObject << /Im1 $image 0 R >> >> '
    '/Contents $contentNum 0 R >>',
  );
  builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
  final catalog = builder.addObject('<< /Type /Catalog /Pages $pages 0 R >>');
  return PdfExtractor.fromBytes(builder.build(root: catalog));
}

PdfExtractor contentPdf(String content) {
  final builder = PdfBuilder();
  final contentNum = builder.addStream('', content.codeUnits);
  final pages = builder.reserveObject();
  final page = builder.addObject(
    '<< /Type /Page /Parent $pages 0 R /MediaBox [0 0 300 300] '
    '/Resources << >> /Contents $contentNum 0 R >>',
  );
  builder.setObject(pages, '<< /Type /Pages /Kids [$page 0 R] /Count 1 >>');
  final catalog = builder.addObject('<< /Type /Catalog /Pages $pages 0 R >>');
  return PdfExtractor.fromBytes(builder.build(root: catalog));
}

PdfImage onlyImage(PdfExtractor extractor) {
  final imgs = extractor.extract().whereType<PdfImage>().toList();
  expect(imgs, hasLength(1));
  return imgs.first;
}

void main() {
  group('raw and compressed images', () {
    test('raw RGB image', () {
      final data = [255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255];
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 2 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8',
          data,
        ),
      );
      final image = onlyImage(extractor);
      expect(image.width, 2);
      expect(image.height, 2);
      expect(image.format, PdfImageFormat.png);
      expect(image.colorSpace.type, PdfColorSpaceType.deviceRGB);
      expect(image.rawBytes, data);
      expect(image.bounds, const PdfRect(10, 190, 110, 290));
      final png = decodePng(image.bytes);
      expect(png.width, 2);
      expect(png.height, 2);
      expect(png.colorType, 2);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0]);
      expect(png.pixel(0, 1), [0, 0, 255]);
      expect(png.pixel(1, 1), [255, 255, 255]);
    });

    test('Flate RGB image', () {
      final data = [255, 0, 0, 0, 255, 0];
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8',
          data,
          flate: true,
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0]);
    });

    test('PNG predictor image', () {
      final raw = <int>[
        1, 10, 20, 30, 10, 10, 10, // Sub
        2, 5, 5, 5, 5, 5, 5, // Up
      ];
      final compressed = const ZLibEncoder().encodeBytes(raw);
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 2 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
          '/Filter /FlateDecode '
          '/DecodeParms << /Predictor 15 /Colors 3 '
          '/BitsPerComponent 8 /Columns 2 >>',
          compressed,
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [10, 20, 30]);
      expect(png.pixel(1, 0), [20, 30, 40]);
      expect(png.pixel(0, 1), [15, 25, 35]);
      expect(png.pixel(1, 1), [25, 35, 45]);
    });

    test('TIFF predictor image', () {
      final original = <int>[10, 20, 30, 20, 30, 40, 15, 25, 35, 25, 35, 45];
      final encoded = encodeTiffPredictor(original, 3, 2, 2);
      final compressed = const ZLibEncoder().encodeBytes(encoded);
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 2 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
          '/Filter /FlateDecode '
          '/DecodeParms << /Predictor 2 /Colors 3 '
          '/BitsPerComponent 8 /Columns 2 >>',
          compressed,
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [10, 20, 30]);
      expect(png.pixel(1, 1), [25, 35, 45]);
    });
  });

  group('color spaces and bit depths', () {
    test('indexed image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace [/Indexed /DeviceRGB 1 <FF000000FF00>] '
          '/BitsPerComponent 8',
          [0, 1],
        ),
      );
      final image = onlyImage(extractor);
      expect(image.colorSpace.type, PdfColorSpaceType.indexed);
      final png = decodePng(image.bytes);
      expect(png.colorType, 2);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0]);
    });

    test('device gray image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 8',
          [0, 255],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.colorType, 0);
      expect(png.pixel(0, 0), [0]);
      expect(png.pixel(1, 0), [255]);
    });

    test('device CMYK image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace /DeviceCMYK /BitsPerComponent 8',
          [0, 255, 255, 0, 0, 0, 0, 255],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.colorType, 2);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 0, 0]);
    });

    test('1-bit gray image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 8 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 1',
          [0xAA],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255]);
      expect(png.pixel(1, 0), [0]);
      expect(png.pixel(2, 0), [255]);
      expect(png.pixel(7, 0), [0]);
    });

    test('2-bit gray image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 4 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 2',
          [0x1B],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [0]);
      expect(png.pixel(1, 0), [85]);
      expect(png.pixel(2, 0), [170]);
      expect(png.pixel(3, 0), [255]);
    });

    test('4-bit gray image', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 4',
          [0x0F],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [0]);
      expect(png.pixel(1, 0), [255]);
    });

    test('decode array inverts values', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 8 /Decode [1 0]',
          [0, 255],
        ),
      );
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255]);
      expect(png.pixel(1, 0), [0]);
    });

    test('image mask', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 8 /Height 1 '
          '/ImageMask true /BitsPerComponent 1',
          [0xAA],
        ),
      );
      final image = onlyImage(extractor);
      expect(image.isImageMask, isTrue);
      final png = decodePng(image.bytes);
      expect(png.colorType, 0);
      expect(png.pixel(0, 0), [255]);
      expect(png.pixel(1, 0), [0]);
    });

    test('ICCBased color space', () {
      final extractor = imagePdf(
        addImage: (b) {
          final icc = b.addStream('/N 3', [0, 0, 0]);
          return b.addStream(
            '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
            '/ColorSpace [/ICCBased $icc 0 R] /BitsPerComponent 8',
            [255, 0, 0],
          );
        },
      );
      final image = onlyImage(extractor);
      expect(image.colorSpace.type, PdfColorSpaceType.iccBased);
      expect(image.colorSpace.components, 3);
      expect(image.colorSpace.isRgb, isTrue);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255, 0, 0]);
    });

    test('Separation color space', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace [/Separation /Black /DeviceGray '
          '<< /FunctionType 2 /Domain [0 1] /C0 [0] /C1 [1] /N 1 >>] '
          '/BitsPerComponent 8',
          [128],
        ),
      );
      final image = onlyImage(extractor);
      expect(image.colorSpace.type, PdfColorSpaceType.separation);
      expect(image.colorSpace.components, 1);
      expect(image.colorSpace.base?.type, PdfColorSpaceType.deviceGray);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [128]);
    });

    test('DeviceN color space', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace [/DeviceN [/Cyan /Magenta] /DeviceCMYK '
          '<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] '
          '/C1 [1 1 1 1] /N 1 >>] /BitsPerComponent 8',
          [10, 20],
        ),
      );
      final image = onlyImage(extractor);
      expect(image.colorSpace.type, PdfColorSpaceType.deviceN);
      expect(image.colorSpace.components, 2);
      expect(image.colorSpace.colorantNames, ['Cyan', 'Magenta']);
      final png = decodePng(image.bytes);
      expect(png.colorType, 0);
      expect(png.pixel(0, 0), [10]);
    });

    test('CalGray, CalRGB and Lab color spaces', () {
      final calGray = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace [/CalGray << /WhitePoint [1 1 1] >>] '
          '/BitsPerComponent 8',
          [128],
        ),
      );
      final grayImage = onlyImage(calGray);
      expect(grayImage.colorSpace.type, PdfColorSpaceType.calGray);
      expect(grayImage.colorSpace.components, 1);
      expect(decodePng(grayImage.bytes).pixel(0, 0), [128]);

      final calRgb = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace [/CalRGB << /WhitePoint [1 1 1] >>] '
          '/BitsPerComponent 8',
          [1, 2, 3],
        ),
      );
      final rgbImage = onlyImage(calRgb);
      expect(rgbImage.colorSpace.type, PdfColorSpaceType.calRGB);
      expect(rgbImage.colorSpace.components, 3);
      expect(decodePng(rgbImage.bytes).pixel(0, 0), [1, 2, 3]);

      final lab = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace [/Lab << /WhitePoint [1 1 1] >>] '
          '/BitsPerComponent 8',
          [10, 20, 30],
        ),
      );
      final labImage = onlyImage(lab);
      expect(labImage.colorSpace.type, PdfColorSpaceType.lab);
      expect(labImage.colorSpace.components, 3);
      expect(decodePng(labImage.bytes).pixel(0, 0), [10, 20, 30]);
    });

    test('interpolate metadata', () {
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 8 /Interpolate true',
          [128],
        ),
      );
      expect(onlyImage(extractor).interpolate, isTrue);
    });
  });

  group('soft masks', () {
    test('SMask produces alpha channel', () {
      final extractor = imagePdf(
        addImage: (b) {
          final smask = b.addStream(
            '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
            '/ColorSpace /DeviceGray /BitsPerComponent 8',
            [0, 255],
          );
          return b.addStream(
            '/Type /XObject /Subtype /Image /Width 2 /Height 1 '
            '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
            '/SMask $smask 0 R',
            [255, 0, 0, 0, 255, 0],
          );
        },
      );
      final image = onlyImage(extractor);
      expect(image.smaskWidth, 2);
      expect(image.smaskHeight, 1);
      expect(image.smaskBytes, [0, 255]);
      final png = decodePng(image.bytes);
      expect(png.colorType, 6);
      expect(png.pixel(0, 0), [255, 0, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0, 255]);
    });
  });

  group('inline images', () {
    test('unfiltered inline image', () {
      final data = [255, 0, 0, 0, 255, 0];
      final content =
          'q 100 0 0 100 10 10 cm '
          'BI /W 2 /H 1 /BPC 8 /CS /RGB ID '
          '${String.fromCharCodes(data)} EI Q';
      final extractor = contentPdf(content);
      final image = onlyImage(extractor);
      expect(image.width, 2);
      expect(image.height, 1);
      expect(image.format, PdfImageFormat.png);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0]);
    });

    test('ASCIIHex inline image', () {
      final data = [255, 0, 0, 0, 255, 0];
      final hex = encodeAsciiHex(data);
      final content =
          'q 100 0 0 100 10 10 cm '
          'BI /W 2 /H 1 /BPC 8 /CS /RGB /F /AHx ID '
          '${String.fromCharCodes(hex)} EI Q';
      final extractor = contentPdf(content);
      final image = onlyImage(extractor);
      final png = decodePng(image.bytes);
      expect(png.pixel(0, 0), [255, 0, 0]);
      expect(png.pixel(1, 0), [0, 255, 0]);
    });
  });

  group('image codecs', () {
    test('DCTDecode passthrough', () {
      final jpeg = [0xFF, 0xD8, 0xFF, 0xD9];
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode',
          jpeg,
        ),
      );
      final image = onlyImage(extractor);
      expect(image.format, PdfImageFormat.jpeg);
      expect(image.bytes, jpeg);
    });

    test('ASCII85 then DCTDecode', () {
      final jpeg = [0xFF, 0xD8, 0xFF, 0xD9];
      final encoded = encodeAscii85(jpeg);
      final extractor = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
          '/Filter [/ASCII85Decode /DCTDecode]',
          encoded,
        ),
      );
      final image = onlyImage(extractor);
      expect(image.format, PdfImageFormat.jpeg);
      expect(image.bytes, jpeg);
    });

    test('JPXDecode and JBIG2Decode format detection', () {
      final jpx = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /JPXDecode',
          [1, 2, 3],
        ),
      );
      expect(onlyImage(jpx).format, PdfImageFormat.jpeg2000);
      final jbig2 = imagePdf(
        addImage: (b) => b.addStream(
          '/Type /XObject /Subtype /Image /Width 1 /Height 1 '
          '/ColorSpace /DeviceGray /BitsPerComponent 1 /Filter /JBIG2Decode',
          [1, 2, 3],
        ),
      );
      expect(onlyImage(jbig2).format, PdfImageFormat.jbig2);
    });
  });
}
