# pdf_parser

A fast PDF parser for extracting text and images, with bounding boxes, font information, and style metadata.

<sub>**AI disclaimer:** DeepSeek Flash 4.1 was used to write this entire module, including tests and documentation. The code has been audited by GPT 6.1 Terra but not by me (@Komposten).</sub>

## Features

- Extracts text lines and images from PDF pages.
- Includes bounding boxes, page index, font name/family/style, font size, bold, italic, monospace/serif hints, text color, and rendering mode.
- Handles English, Swedish, Chinese, Arabic, and other Unicode text via `ToUnicode` CMaps, standard encodings, Type1 built-in encodings, and TrueType `cmap` fallback.
- Supports classic xref tables, xref streams, object streams, incremental updates, and a fallback object scan for damaged files.
- Supports Flate, ASCIIHex, ASCII85, RunLength, LZW, and Brotli stream filters, including PNG and TIFF predictors.
- Extracts JPEG (passthrough), lossless images (re-encoded as PNG), inline images, image masks, and soft masks.
- Lazy, page-by-page extraction: taking only the first few elements does not parse the whole document.
- Works on both the Dart VM and the web.

## Usage

```dart
import 'dart:io';

import 'package:pdf_parser/pdf_parser.dart';

void main() {
  final extractor = PdfExtractor.fromBytes(File('book.pdf').readAsBytesSync());
  print('Pages: ${extractor.pageCount}');

  for (final element in extractor.extract(fromPage: 0, toPage: 9)) {
    switch (element) {
      case PdfTextLine line:
        print('${line.pageNumber}: ${line.text}');
        print('  font: ${line.fontName} ${line.fontSize.toStringAsFixed(1)}pt '
            'bold=${line.bold} italic=${line.italic}');
        print('  bounds: ${line.bounds}');
      case PdfImage image:
        print('${image.pageNumber}: image ${image.width}x${image.height} '
            '${image.format} at ${image.bounds}');
        // image.bytes contains JPEG/PNG/raw data depending on image.format.
    }
  }
}
```

### Page ranges

`fromPage` and `toPage` are zero-based and **inclusive**. If `toPage` is null,
extraction continues through the last page. A `toPage` beyond the last page is
clamped. `extractPage(pageIndex)` extracts a single page.

### Coordinate system

All public bounding boxes are in PDF points (1/72 inch), relative to the
page's visible box (`CropBox`, or `MediaBox` if no `CropBox` is present), with
the origin at the **top-left**, x pointing right, and y pointing down. Page
rotation (`/Rotate`) and `/UserUnit` are applied. `PdfExtractor.pageSize`
returns the visible page size after rotation.

### Text bounding boxes

By default, text bounding boxes use the font's ascent and descent from its
font descriptor. Pass `textBoundsMode: PdfTextBoundsMode.baselineFontHeight`
to `PdfExtractor.fromBytes` to instead use the baseline as the bottom and one
font height (1 em) above the baseline as the top.

### Text lines and styles

A `PdfTextLine` contains one or more `PdfTextSpan`s. A line can mix styles
(for example a bold word inside regular text). `line.text` is the concatenation
of all spans, and `line.style` is the first span's style. Convenience getters
such as `line.bold`, `line.italic`, `line.fontName`, and `line.fontSize` are
also provided.

Common ligatures (`fi`, `fl`, `ff`, `ffi`, `ffl`) are expanded to their ASCII
sequences in extracted text.

### Images

`PdfImage.bytes` returns image data in `PdfImage.format`:

- `PdfImageFormat.jpeg`: JPEG passthrough (`DCTDecode`).
- `PdfImageFormat.png`: lossless images decoded and re-encoded as PNG.
- `PdfImageFormat.jpeg2000`, `ccitt`, `jbig2`: raw encoded data for those
  codecs (not decoded).
- `PdfImageFormat.raw`: raw stream bytes for unsupported filters.

`PdfImage.rawBytes` contains the decoded stream bytes after lossless filters.
`PdfImage.smaskBytes` exposes 8-bit alpha values from a soft mask, and PNG
output combines the soft mask into an alpha channel when possible.

## Limitations

- Encrypted PDFs are not supported; opening one throws
  `PdfEncryptedException`.
- Annotations, form field values, outlines, and attachments are not extracted.
- CCITT, JBIG2, and JPEG 2000 image data is returned encoded, not decoded.
- This is not a complete PDF renderer or a full PDF implementation; the focus
  is fast extraction of text and images from books and similar documents.

## Benchmark

The benchmark uses the gitignored files `local/medium-en.pdf` and
`local/medium-cn.pdf`:

```sh
dart run test/benchmark.dart
```

The benchmark file is named `benchmark.dart` (not `*_test.dart`), so it is not
run by `dart test`.

### Comparison with syncfusion_flutter_pdf

The `tool/syncfusion_benchmark/` package contains two scripts that compare
`pdf_parser` with
[`syncfusion_flutter_pdf`](https://pub.dev/packages/syncfusion_flutter_pdf):

- `test/benchmark.dart` compares text extraction performance.
- `test/compare.dart` prints text lines with bounds, fonts, sizes, and styles
  from both parsers for a sample page.

`syncfusion_flutter_pdf` depends on Flutter, so these scripts are run with
`flutter test` from the tool package:

```sh
cd tool/syncfusion_benchmark
flutter pub get
flutter test test/benchmark.dart
flutter test test/compare.dart
```

The comparison script defaults to page 10 (index 9) of `local/medium-en.pdf`.
Override the file and page with `--dart-define=PDF=...` and
`--dart-define=PAGE=...`. It is for visual comparison only and does not assert
parity.

## Tests

```sh
dart test
dart test --platform chrome
```

Tests use sample PDFs from the
[py-pdf/sample-files](https://github.com/py-pdf/sample-files) repository
(CC-BY-SA-4.0), cloned at a pinned commit into the gitignored
`local/sample-files/` directory by `test/setup.dart`, plus synthetic PDFs built
in `test/helpers.dart` for edge cases such as encodings, filters, predictors,
inline images, soft masks, incremental updates, and broken xref tables.

If `local/sample-files/` does not exist yet, run:

```sh
dart run test/setup.dart
```
