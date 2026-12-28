import 'dart:io';

import 'package:pdf_parser/pdf_parser.dart';

void main(List<String> args) {
  final path = args.isNotEmpty ? args[0] : 'book.pdf';
  final extractor = PdfExtractor.fromBytes(File(path).readAsBytesSync());
  print('Pages: ${extractor.pageCount}');

  for (final element in extractor.extract(fromPage: 0, toPage: 2)) {
    switch (element) {
      case PdfTextLine line:
        print('${line.pageNumber}: ${line.text}');
        print(
          '  ${line.fontName} ${line.fontSize.toStringAsFixed(1)}pt '
          'bold=${line.bold} italic=${line.italic} '
          'bounds=${line.bounds}',
        );
      case PdfImage image:
        print(
          '${image.pageNumber}: image ${image.width}x${image.height} '
          '${image.format} bounds=${image.bounds}',
        );
    }
  }
}
