import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_parser/pdf_parser.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' hide PdfImage;

import 'util/paths.dart';

const _pdfOverride = String.fromEnvironment('PDF');
const _pageOverride = int.fromEnvironment('PAGE', defaultValue: -1);
const _verbose = bool.fromEnvironment('VERBOSE');

void main() {
  test('compare pdf_parser and syncfusion_flutter_pdf text lines', () {
    final file = _resolvePdfFile();
    if (file == null) {
      print(
        'No comparison PDF found. Place local/medium-en.pdf in pdf_parser/ or '
        'run `dart run test/setup.dart` to clone the sample files, then pass '
        '--dart-define=PDF=local/sample-files/... if needed.',
      );
      return;
    }

    final bytes = file.readAsBytesSync();
    final extractor = PdfExtractor.fromBytes(bytes);
    final pageCount = extractor.pageCount;
    if (pageCount == 0) {
      print('${file.path} has no pages.');
      return;
    }

    final requestedPage = _pageOverride >= 0 ? _pageOverride : 9;
    final pageIndex = requestedPage.clamp(0, pageCount - 1);
    if (pageIndex != requestedPage) {
      print(
        'Requested page index $requestedPage is out of range; using $pageIndex.',
      );
    }

    print('PDF: ${file.path}');
    print('Page: ${pageIndex + 1} (index $pageIndex) of $pageCount');

    final ourPageSize = extractor.pageSize(pageIndex);
    final ourElements = extractor.extractPage(pageIndex).toList();
    final ourLines = ourElements.whereType<PdfTextLine>().toList();
    final ourImages = ourElements.whereType<PdfImage>().toList();

    print(
      'pdf_parser page size: '
      '${_fmtSize(ourPageSize.width, ourPageSize.height)}',
    );
    print('');

    print(
      '=== pdf_parser: ${ourLines.length} lines, '
      '${ourImages.length} images ===',
    );
    for (var i = 0; i < ourLines.length; i++) {
      final line = ourLines[i];
      print('[${i.toString().padLeft(3)}] "${line.text}"');
      print(
        '      bounds: ${_fmtRect(line.bounds.left, line.bounds.top, line.bounds.right, line.bounds.bottom)}',
      );
      print(
        '      font: ${line.fontName}'
        '${line.fontFamily != null ? ' (family: ${line.fontFamily})' : ''}',
      );
      print(
        '      size: ${line.fontSize.toStringAsFixed(2)} pt, '
        'bold: ${line.bold}, italic: ${line.italic}, '
        'monospace: ${line.monospace}, serif: ${line.serif}',
      );
      print(
        '      color: ${line.color.toHex()} (alpha ${line.color.alpha}), '
        'renderingMode: ${line.renderingMode}, spans: ${line.spans.length}',
      );
      if (_verbose) {
        for (var j = 0; j < line.spans.length; j++) {
          final span = line.spans[j];
          print(
            '      span[$j]: "${span.text}" '
            'bounds=${_fmtRect(span.bounds.left, span.bounds.top, span.bounds.right, span.bounds.bottom)} '
            'font=${span.style.fontName} '
            'size=${span.style.fontSize.toStringAsFixed(2)} '
            'bold=${span.style.bold} italic=${span.style.italic}',
          );
        }
      }
    }
    print('');

    List<TextLine> sfLines = [];
    String? sfError;
    String? sfPageSize;
    String? sfRotation;
    try {
      final document = PdfDocument(inputBytes: bytes);
      try {
        final page = document.pages[pageIndex];
        sfPageSize = _fmtSize(page.size.width, page.size.height);
        sfRotation = page.rotation.toString();
        sfLines = PdfTextExtractor(
          document,
        ).extractTextLines(startPageIndex: pageIndex, endPageIndex: pageIndex);
      } finally {
        document.dispose();
      }
    } catch (e) {
      sfError = e.toString();
    }

    if (sfError != null) {
      print('=== syncfusion_flutter_pdf: FAILED: $sfError ===');
    } else {
      print('syncfusion page size: $sfPageSize, rotation: $sfRotation');
      print('');
      print('=== syncfusion_flutter_pdf: ${sfLines.length} lines ===');
      for (var i = 0; i < sfLines.length; i++) {
        final line = sfLines[i];
        print('[${i.toString().padLeft(3)}] "${line.text}"');
        print(
          '      bounds: ${_fmtRect(line.bounds.left, line.bounds.top, line.bounds.right, line.bounds.bottom)}',
        );
        print('      font: ${line.fontName}');
        print(
          '      size: ${line.fontSize.toStringAsFixed(2)} pt, '
          'style: ${line.fontStyle.map((s) => s.name).join(', ')}',
        );
        print('      words: ${line.wordCollection.length}');
        if (_verbose) {
          for (var j = 0; j < line.wordCollection.length; j++) {
            final word = line.wordCollection[j];
            print(
              '      word[$j]: "${word.text}" '
              'bounds=${_fmtRect(word.bounds.left, word.bounds.top, word.bounds.right, word.bounds.bottom)} '
              'font=${word.fontName} '
              'size=${word.fontSize.toStringAsFixed(2)} '
              'style=${word.fontStyle.map((s) => s.name).join(', ')}',
            );
          }
        }
      }
    }
    print('');

    final ourText = ourLines.map((line) => line.text).join('\n');
    final sfText = sfLines.map((line) => line.text).join('\n');
    print('=== summary ===');
    print(
      'pdf_parser: ${ourLines.length} lines, ${ourText.length} chars, '
      '${ourImages.length} images',
    );
    if (sfError != null) {
      print('syncfusion_flutter_pdf: failed');
    } else {
      print(
        'syncfusion_flutter_pdf: ${sfLines.length} lines, '
        '${sfText.length} chars',
      );
      final ourNormalized = _normalize(ourText, collapseLineBreaks: true);
      final sfNormalized = _normalize(sfText, collapseLineBreaks: true);
      print('normalized text equal:');
      print(
        '  with line breaks: ${_normalize(ourText, collapseLineBreaks: false) == _normalize(sfText, collapseLineBreaks: false)}',
      );
      print('  no line breaks:   ${ourNormalized == sfNormalized}');
      if (ourNormalized != sfNormalized) {
        _printFirstDiff(ourNormalized, sfNormalized);
      }
    }
    print(
      'Note: differences are expected; this script does not require parity.',
    );
  });
}

File? _resolvePdfFile() {
  if (_pdfOverride.isNotEmpty) {
    final file = File(_pdfOverride).isAbsolute
        ? File(_pdfOverride)
        : resolvePdfParserFile(_pdfOverride);
    if (!file.existsSync()) {
      print('PDF not found: ${file.path}');
      return null;
    }
    return file;
  }

  final candidates = [
    'local/medium-en.pdf',
    'local/sample-files/004-pdflatex-4-pages/pdflatex-4-pages.pdf',
    'local/sample-files/001-trivial/minimal-document.pdf',
  ];
  for (final relativePath in candidates) {
    final file = resolvePdfParserFile(relativePath);
    if (file.existsSync()) return file;
  }
  return null;
}

String _normalize(String text, {bool collapseLineBreaks = false}) {
  var normalized = text;
  if (collapseLineBreaks) {
    normalized = normalized.replaceAll(RegExp(r'[\n\r]'), '');
  }
  normalized.replaceAll(RegExp(r'\s+'), ' ').trim();
  return normalized;
}

void _printFirstDiff(String a, String b) {
  final diffIndex = _firstDiffIndex(a, b);
  final contextStart = diffIndex > 40 ? diffIndex - 40 : 0;
  final contextEnd = diffIndex + 40;

  print('  first diff at index $diffIndex:');
  print('    pdf_parser: ...${_context(a, contextStart, contextEnd)}...');
  print('    syncfusion: ...${_context(b, contextStart, contextEnd)}...');
  print('    pdf_parser char: ${_describeChar(a, diffIndex)}');
  print('    syncfusion char: ${_describeChar(b, diffIndex)}');
}

int _firstDiffIndex(String a, String b) {
  final minLength = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < minLength; i++) {
    if (a.codeUnitAt(i) != b.codeUnitAt(i)) return i;
  }
  return minLength;
}

String _context(String text, int start, int end) {
  if (start >= text.length) return '';
  final clampedEnd = end > text.length ? text.length : end;
  return text.substring(start, clampedEnd);
}

String _describeChar(String text, int index) {
  if (index >= text.length) return '<end of text>';
  final char = text[index];
  return '"$char" (U+${text.codeUnitAt(index).toRadixString(16).toUpperCase().padLeft(4, '0')})';
}

String _fmtRect(double left, double top, double right, double bottom) =>
    '(${left.toStringAsFixed(2)}, ${top.toStringAsFixed(2)}, '
    '${right.toStringAsFixed(2)}, ${bottom.toStringAsFixed(2)})';

String _fmtSize(double width, double height) =>
    '${width.toStringAsFixed(2)} x ${height.toStringAsFixed(2)} pt';
