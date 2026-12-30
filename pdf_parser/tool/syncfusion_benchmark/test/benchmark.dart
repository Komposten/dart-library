import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_parser/pdf_parser.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' hide PdfImage;

import 'util/paths.dart';

const _iterations = int.fromEnvironment('ITERATIONS', defaultValue: 3);

void main() {
  test('benchmark pdf_parser vs syncfusion_flutter_pdf text extraction', () {
    final files = ['local/medium-en.pdf', 'local/medium-cn.pdf'];
    var foundAny = false;
    for (final relativePath in files) {
      final file = resolvePdfParserFile(relativePath);
      if (!file.existsSync()) {
        print('Skipping $relativePath (not found)');
        continue;
      }
      foundAny = true;
      _benchmarkFile(file, relativePath, _iterations);
    }
    if (!foundAny) {
      print(
        'No benchmark PDFs found. Place medium-en.pdf and medium-cn.pdf in '
        'pdf_parser/local/ to run the benchmark.',
      );
    }
  });
}

void _benchmarkFile(File file, String displayPath, int iterations) {
  final bytes = file.readAsBytesSync();
  final sizeMb = bytes.length / (1024 * 1024);
  print('=== $displayPath (${sizeMb.toStringAsFixed(2)} MB) ===');
  print('(best of $iterations iterations)');

  var bestOurOpenMs = double.infinity;
  var bestOurExtractMs = double.infinity;
  var ourPages = 0;
  var ourLines = 0;
  var ourChars = 0;
  var ourImages = 0;

  for (var i = 0; i < iterations; i++) {
    final openWatch = Stopwatch()..start();
    final extractor = PdfExtractor.fromBytes(bytes);
    ourPages = extractor.pageCount;
    openWatch.stop();
    bestOurOpenMs = _min(bestOurOpenMs, openWatch.elapsedMicroseconds / 1000);

    var lineCount = 0;
    var charCount = 0;
    var imageCount = 0;
    final extractWatch = Stopwatch()..start();
    for (final element in extractor.extract()) {
      if (element is PdfTextLine) {
        lineCount++;
        charCount += element.text.length;
      } else if (element is PdfImage) {
        imageCount++;
      }
    }
    extractWatch.stop();
    bestOurExtractMs = _min(
      bestOurExtractMs,
      extractWatch.elapsedMicroseconds / 1000,
    );
    ourLines = lineCount;
    ourChars = charCount;
    ourImages = imageCount;
  }

  var bestSfOpenMs = double.infinity;
  var bestSfTextMs = double.infinity;
  var bestSfLinesMs = double.infinity;
  var sfChars = 0;
  var sfLines = 0;
  String? sfError;

  for (var i = 0; i < iterations; i++) {
    PdfDocument? document;
    try {
      final openWatch = Stopwatch()..start();
      document = PdfDocument(inputBytes: bytes);
      openWatch.stop();
      bestSfOpenMs = _min(bestSfOpenMs, openWatch.elapsedMicroseconds / 1000);

      final textWatch = Stopwatch()..start();
      final text = PdfTextExtractor(document).extractText();
      textWatch.stop();
      bestSfTextMs = _min(bestSfTextMs, textWatch.elapsedMicroseconds / 1000);
      sfChars = text.length;

      final linesWatch = Stopwatch()..start();
      final lines = PdfTextExtractor(document).extractTextLines();
      linesWatch.stop();
      bestSfLinesMs = _min(
        bestSfLinesMs,
        linesWatch.elapsedMicroseconds / 1000,
      );
      sfLines = lines.length;
    } catch (e) {
      sfError = e.toString();
      break;
    } finally {
      document?.dispose();
    }
  }

  final ourTotalMs = bestOurOpenMs + bestOurExtractMs;
  print('pdf_parser:');
  print(
    '  pages: $ourPages, lines: $ourLines, chars: $ourChars, '
    'images: $ourImages',
  );
  print(
    '  open: ${_fmt(bestOurOpenMs)} ms, '
    'extract: ${_fmt(bestOurExtractMs)} ms, '
    'total: ${_fmt(ourTotalMs)} ms',
  );
  print(
    '  throughput: ${_pagesPerSecond(ourPages, ourTotalMs)} pages/s, '
    '${_mbPerSecond(sizeMb, ourTotalMs)} MB/s',
  );

  if (sfError != null) {
    print('syncfusion_flutter_pdf: FAILED: $sfError');
  } else {
    final sfTextTotalMs = bestSfOpenMs + bestSfTextMs;
    final sfLinesTotalMs = bestSfOpenMs + bestSfLinesMs;
    print('syncfusion_flutter_pdf:');
    print('  lines: $sfLines, chars: $sfChars');
    print(
      '  open: ${_fmt(bestSfOpenMs)} ms, '
      'extractText: ${_fmt(bestSfTextMs)} ms, '
      'total: ${_fmt(sfTextTotalMs)} ms',
    );
    print(
      '  extractTextLines: ${_fmt(bestSfLinesMs)} ms, '
      'total: ${_fmt(sfLinesTotalMs)} ms',
    );
    print(
      '  speedup (extractText): ${_fmt(sfTextTotalMs / ourTotalMs)}x, '
      '(extractTextLines): ${_fmt(sfLinesTotalMs / ourTotalMs)}x',
    );
  }
  print('');
}

double _min(double a, double b) => a < b ? a : b;

String _fmt(double value) => value.toStringAsFixed(1);

String _pagesPerSecond(int pages, double totalMs) =>
    totalMs > 0 ? (pages / (totalMs / 1000)).toStringAsFixed(0) : '0';

String _mbPerSecond(double sizeMb, double totalMs) =>
    totalMs > 0 ? (sizeMb / (totalMs / 1000)).toStringAsFixed(1) : '0.0';
