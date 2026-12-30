import 'dart:io';

import 'package:pdf_parser/pdf_parser.dart';

/// Runnable benchmark for the parser.
///
/// Run with:
///   dart run test/benchmark.dart
///
/// It uses `local/medium-en.pdf` and `local/medium-cn.pdf` (gitignored).
/// The file name intentionally does not end in `_test.dart`, so `dart test`
/// does not run it.
void main(List<String> args) {
  final iterations = _parseIterations(args);
  final files = ['local/medium-en.pdf', 'local/medium-cn.pdf'];
  var foundAny = false;
  for (final path in files) {
    final file = File(path);
    if (!file.existsSync()) {
      print('Skipping $path (not found)');
      continue;
    }
    foundAny = true;
    _benchmarkFile(file, iterations);
  }
  if (!foundAny) {
    print(
      'No benchmark PDFs found. Place medium-en.pdf and medium-cn.pdf in '
      'local/ to run the benchmark.',
    );
  }
}

int _parseIterations(List<String> args) {
  for (final arg in args) {
    if (arg.startsWith('--iterations=')) {
      final value = int.tryParse(arg.substring('--iterations='.length));
      if (value != null && value > 0) return value;
    }
  }
  return 3;
}

void _benchmarkFile(File file, int iterations) {
  final sizeBytes = file.lengthSync();
  final sizeMb = sizeBytes / (1024 * 1024);
  print('=== ${file.path} (${sizeMb.toStringAsFixed(2)} MB) ===');

  var bestOpenMs = double.infinity;
  var bestExtractMs = double.infinity;
  var bestBytesMs = double.infinity;
  var pages = 0;
  var lines = 0;
  var images = 0;
  var chars = 0;
  var imageBytes = 0;

  for (var i = 0; i < iterations; i++) {
    final openWatch = Stopwatch()..start();
    final extractor = PdfExtractor.fromBytes(file.readAsBytesSync());
    final pageCount = extractor.pageCount;
    openWatch.stop();
    if (openWatch.elapsedMicroseconds / 1000 < bestOpenMs) {
      bestOpenMs = openWatch.elapsedMicroseconds / 1000;
    }

    var lineCount = 0;
    var imageCount = 0;
    var charCount = 0;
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
    final extractMs = extractWatch.elapsedMicroseconds / 1000;
    if (extractMs < bestExtractMs) bestExtractMs = extractMs;

    var byteCount = 0;
    final bytesExtractor = PdfExtractor.fromBytes(file.readAsBytesSync());
    final bytesWatch = Stopwatch()..start();
    for (final element in bytesExtractor.extract()) {
      if (element is PdfImage) {
        byteCount += element.bytes.length;
      }
    }
    bytesWatch.stop();
    final bytesMs = bytesWatch.elapsedMicroseconds / 1000;
    if (bytesMs < bestBytesMs) bestBytesMs = bytesMs;

    pages = pageCount;
    lines = lineCount;
    images = imageCount;
    chars = charCount;
    imageBytes = byteCount;
  }

  final totalMs = bestOpenMs + bestExtractMs;
  final pagesPerSecond = totalMs > 0 ? pages / (totalMs / 1000) : 0;
  final mbPerSecond = totalMs > 0 ? sizeMb / (totalMs / 1000) : 0;
  print(
    'pages: $pages, lines: $lines, images: $images, chars: $chars, '
    'image bytes: $imageBytes',
  );
  print(
    'open: ${bestOpenMs.toStringAsFixed(1)} ms, '
    'extract: ${bestExtractMs.toStringAsFixed(1)} ms, '
    'extract+image bytes: ${bestBytesMs.toStringAsFixed(1)} ms',
  );
  print(
    'total: ${totalMs.toStringAsFixed(1)} ms '
    '(${pagesPerSecond.toStringAsFixed(0)} pages/s, '
    '${mbPerSecond.toStringAsFixed(1)} MB/s)',
  );
  print('');
}
