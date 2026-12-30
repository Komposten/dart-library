## 1.0.0

- Initial release.
- Extract text lines and images with bounding boxes, page index, font
  metadata, style (size, bold, italic, monospace/serif), color, and rendering
  mode.
- Configurable text bounding boxes via `PdfTextBoundsMode` (font
  ascent/descent or baseline plus font height).
- Lazy `PdfExtractor.extract({int fromPage = 0, int? toPage})` API and
  `extractPage`.
- Support for classic xref tables, xref streams, object streams, incremental
  updates, and fallback object reconstruction.
- Support for Flate, ASCIIHex, ASCII85, RunLength, LZW, and Brotli filters with
  PNG and TIFF predictors.
- Support for Type1/TrueType/Type3/Type0 fonts, standard encodings,
  Differences arrays, Type1 built-in encodings, ToUnicode CMaps, and TrueType
  cmap fallback.
- Image extraction for JPEG passthrough, lossless PNG re-encoding, inline
  images, image masks, and soft masks.
- Runnable benchmark in `test/benchmark.dart`.
