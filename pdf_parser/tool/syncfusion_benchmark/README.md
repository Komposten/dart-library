# syncfusion_benchmark

The original reason for making this PDF parser was that [`syncfusion_flutter_pdf`](https://pub.dev/packages/syncfusion_flutter_pdf)'s text extraction is quite slow.

This sub-module contains benchmarking files to compare the output and performance of [`pdf_parser`](../../) with syncfusion_flutter_pdf's `PdfTextExtractor`.

---

`syncfusion_flutter_pdf` depends on Flutter (`dart:ui`), so these scripts live in a separate Flutter package and are run with `flutter test` instead of `dart run`.

## Setup

From this directory:

```sh
flutter pub get
```

The scripts use the gitignored PDFs in `pdf_parser/local/`. If `local/medium-en.pdf` or `local/medium-cn.pdf` are missing, the benchmark skips them. The comparison script falls back to the sample files cloned by `dart run test/setup.dart` in the `pdf_parser` package.

## Performance benchmark

```sh
flutter test test/benchmark.dart
```

Compares `pdf_parser`'s text extraction with Syncfusion's `extractText()` and `extractTextLines()`.
The number of iterations defaults to 3 and can be changed with `--dart-define=ITERATIONS=5`.

## Result comparison

```sh
flutter test test/compare.dart
```

Prints the text lines (with bounds, fonts, sizes, and styles) extracted by both parsers for one page.
By default it uses page 10 (index 9) of `local/medium-en.pdf`.

Override the file and page with:

```sh
flutter test test/compare.dart \
  --dart-define=PDF=local/medium-cn.pdf \
  --dart-define=PAGE=9
```

Add `--dart-define=VERBOSE=true` to also print spans/words. This script is for visual comparison only; it does not assert parity.
