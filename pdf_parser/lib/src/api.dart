import 'dart:io';
import 'dart:typed_data';

import 'content.dart';
import 'document.dart';
import 'elements.dart';
import 'geometry.dart';

/// Extracts text and images from a PDF document.
///
/// The extractor is lazy: [extract] returns an [Iterable] that parses pages
/// on demand as it is iterated, so taking only the first few elements does not
/// parse the whole document.
///
/// ```dart
/// final extractor = PdfExtractor.fromFile('book.pdf');
/// for (final element in extractor.extract(fromPage: 0, toPage: 9)) {
///   switch (element) {
///     case PdfTextLine line:
///       print('${line.pageNumber}: ${line.text}');
///     case PdfImage image:
///       print('${image.pageNumber}: image ${image.width}x${image.height}');
///   }
/// }
/// ```
class PdfExtractor {
  final PdfDocument _document;

  /// Creates an extractor for an in-memory PDF.
  PdfExtractor.fromBytes(Uint8List bytes) : _document = PdfDocument(bytes);

  /// Creates an extractor for a PDF file on disk.
  factory PdfExtractor.fromFile(String path) =>
      PdfExtractor.fromBytes(File(path).readAsBytesSync());

  /// The number of pages in the document.
  int get pageCount => _document.pages.length;

  /// The visible size of [pageIndex] in PDF points, after page rotation.
  PdfSize pageSize(int pageIndex) {
    final pages = _document.pages;
    RangeError.checkValueInInterval(
      pageIndex,
      0,
      pages.length - 1,
      'pageIndex',
    );
    return pages[pageIndex].size;
  }

  /// Extracts elements from pages [fromPage] through [toPage] (both inclusive).
  ///
  /// [fromPage] and [toPage] are zero-based. If [toPage] is null, extraction
  /// continues through the last page. If [toPage] is greater than the last
  /// page index, it is clamped to the last page.
  ///
  /// Elements are yielded in content-stream order. Text lines are grouped and
  /// may contain multiple [PdfTextSpan]s with different styles.
  Iterable<PdfElement> extract({int fromPage = 0, int? toPage}) sync* {
    final pages = _document.pages;
    if (pages.isEmpty) return;
    RangeError.checkValueInInterval(fromPage, 0, pages.length - 1, 'fromPage');
    var last = toPage ?? pages.length - 1;
    if (last < fromPage) {
      throw RangeError.range(last, fromPage, pages.length - 1, 'toPage');
    }
    if (last >= pages.length) last = pages.length - 1;
    for (var pageIndex = fromPage; pageIndex <= last; pageIndex++) {
      yield* _extractPage(pageIndex);
    }
  }

  /// Extracts elements from a single page.
  Iterable<PdfElement> extractPage(int pageIndex) sync* {
    final pages = _document.pages;
    RangeError.checkValueInInterval(
      pageIndex,
      0,
      pages.length - 1,
      'pageIndex',
    );
    yield* _extractPage(pageIndex);
  }

  Iterable<PdfElement> _extractPage(int pageIndex) sync* {
    final page = _document.pages[pageIndex];
    final interpreter = ContentInterpreter(_document, page);
    final elements = interpreter.process();
    for (final element in elements) {
      yield element;
    }
  }
}
