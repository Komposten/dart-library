import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:pdf_parser/src/colorspace.dart';
import 'package:pdf_parser/src/document.dart';
import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/filters.dart';
import 'package:pdf_parser/src/geometry.dart';
import 'package:pdf_parser/src/objects.dart';

part 'image.dart';

/// How text bounding boxes are calculated.
enum PdfTextBoundsMode {
  /// Use the font's ascent and descent from its descriptor.
  ascentDescent,

  /// Use the baseline as the bottom and one font height (1 em) above it as
  /// the top.
  baselineFontHeight,
}

/// Base class for elements extracted from a PDF page.
sealed class PdfElement {
  /// Zero-based page index.
  int get pageIndex;

  /// One-based page number.
  int get pageNumber => pageIndex + 1;

  /// Bounding box in PDF points, top-left origin, relative to the visible page.
  PdfRect get bounds;
}

/// Style information for a text span or line.
class PdfTextStyle {
  /// The font's BaseFont name (including any subset prefix), with any
  /// trailing style suffix removed.
  final String fontName;

  /// A cleaned-up font family name, if available.
  final String? fontFamily;

  /// The style suffix stripped from [fontName], if any (e.g. `Bold`, `Italic`).
  final String? fontStyle;

  /// Effective font size in PDF points.
  final double fontSize;

  final bool bold;
  final bool italic;
  final bool monospace;
  final bool serif;

  /// Fill color of the text.
  final PdfColor color;

  /// PDF text rendering mode (0 = fill, 3 = invisible, etc.).
  final int renderingMode;

  /// Character spacing (`Tc`) in unscaled text space units.
  final double characterSpacing;

  /// Word spacing (`Tw`) in unscaled text space units.
  final double wordSpacing;

  /// Horizontal scaling factor (`Tz / 100`).
  final double horizontalScale;

  const PdfTextStyle({
    required this.fontName,
    this.fontFamily,
    this.fontStyle,
    required this.fontSize,
    required this.bold,
    required this.italic,
    required this.monospace,
    required this.serif,
    required this.color,
    required this.renderingMode,
    required this.characterSpacing,
    required this.wordSpacing,
    required this.horizontalScale,
  });

  @override
  String toString() =>
      'PdfTextStyle($fontName, ${fontSize.toStringAsFixed(2)}pt, '
      'bold: $bold, italic: $italic)';
}

/// A run of text with a single style and bounding box.
class PdfTextSpan {
  final String text;
  final PdfRect bounds;
  final PdfTextStyle style;

  const PdfTextSpan({
    required this.text,
    required this.bounds,
    required this.style,
  });

  @override
  String toString() => 'PdfTextSpan("$text", $bounds, $style)';
}

/// A line of text extracted from a page.
///
/// A line may contain multiple [spans] with different styles (for example a
/// bold word inside an otherwise regular line). The [text] is the
/// concatenation of all spans.
///
/// [spans] cannot be empty; constructing a line with an empty span list throws
/// an [ArgumentError].
class PdfTextLine extends PdfElement {
  @override
  final int pageIndex;

  @override
  final PdfRect bounds;

  /// The spans that make up this line.
  ///
  /// This list cannot be empty.
  final List<PdfTextSpan> spans;

  /// The full text of the line.
  final String text;

  /// Creates a text line from one or more [spans].
  ///
  /// Throws an [ArgumentError] if [spans] is empty.
  PdfTextLine({
    required this.pageIndex,
    required this.bounds,
    required List<PdfTextSpan> spans,
    String? text,
  }) : spans = List.unmodifiable(spans),
       text = text ?? spans.map((span) => span.text).join() {
    if (spans.isEmpty) {
      throw ArgumentError.value(spans, 'spans', 'Must not be empty');
    }
  }

  /// Style of the first span (convenience for uniform lines).
  PdfTextStyle get style => spans.first.style;

  String get fontName => style.fontName;
  String? get fontFamily => style.fontFamily;
  String? get fontStyle => style.fontStyle;
  double get fontSize => style.fontSize;
  bool get bold => style.bold;
  bool get italic => style.italic;
  bool get monospace => style.monospace;
  bool get serif => style.serif;
  PdfColor get color => style.color;
  int get renderingMode => style.renderingMode;

  @override
  String toString() =>
      'PdfTextLine(page: $pageIndex, text: "$text", bounds: $bounds)';
}
