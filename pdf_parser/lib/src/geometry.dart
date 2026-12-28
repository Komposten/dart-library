import 'dart:math' as math;

/// A 2D affine transformation matrix in PDF form `[a b c d e f]`.
///
/// A point `(x, y)` is transformed to:
/// `(a * x + c * y + e, b * x + d * y + f)`.
///
/// Composition `a * b` applies `b` first and then `a`.
class Matrix {
  final double a;
  final double b;
  final double c;
  final double d;
  final double e;
  final double f;

  const Matrix(this.a, this.b, this.c, this.d, this.e, this.f);

  static const Matrix identity = Matrix(1, 0, 0, 1, 0, 0);

  factory Matrix.translation(double tx, double ty) =>
      Matrix(1, 0, 0, 1, tx, ty);

  factory Matrix.scale(double sx, double sy) => Matrix(sx, 0, 0, sy, 0, 0);

  Matrix operator *(Matrix other) => Matrix(
    a * other.a + c * other.b,
    b * other.a + d * other.b,
    a * other.c + c * other.d,
    b * other.c + d * other.d,
    a * other.e + c * other.f + e,
    b * other.e + d * other.f + f,
  );

  double get determinant => a * d - b * c;

  /// Length of the transformed x-axis unit vector.
  double get xScale => math.sqrt(a * a + b * b);

  /// Length of the transformed y-axis unit vector.
  double get yScale => math.sqrt(c * c + d * d);

  /// Transforms a point.
  (double, double) transform(double x, double y) =>
      (a * x + c * y + e, b * x + d * y + f);

  /// Transforms a direction vector (ignores translation).
  (double, double) transformVector(double x, double y) =>
      (a * x + c * y, b * x + d * y);

  @override
  String toString() => 'Matrix($a, $b, $c, $d, $e, $f)';
}

/// An axis-aligned rectangle in PDF points.
///
/// Public bounding boxes use a top-left origin with x pointing right and y
/// pointing down, relative to the page's visible box (CropBox, or MediaBox if
/// no CropBox is present), with page rotation applied.
class PdfRect {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const PdfRect(this.left, this.top, this.right, this.bottom);

  factory PdfRect.fromXYWH(
    double left,
    double top,
    double width,
    double height,
  ) => PdfRect(left, top, left + width, top + height);

  double get width => right - left;
  double get height => bottom - top;

  bool get isEmpty => right <= left || bottom <= top;

  PdfRect union(PdfRect other) => PdfRect(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );

  bool contains(double x, double y) =>
      x >= left && x <= right && y >= top && y <= bottom;

  @override
  bool operator ==(Object other) =>
      other is PdfRect &&
      other.left == left &&
      other.top == top &&
      other.right == right &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);

  @override
  String toString() =>
      'PdfRect(left: $left, top: $top, right: $right, bottom: $bottom)';
}

/// A width/height pair in PDF points.
class PdfSize {
  final double width;
  final double height;

  const PdfSize(this.width, this.height);

  @override
  bool operator ==(Object other) =>
      other is PdfSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'PdfSize($width, $height)';
}

/// An RGB color with an optional alpha channel, each component in 0..255.
class PdfColor {
  final int red;
  final int green;
  final int blue;
  final int alpha;

  const PdfColor(this.red, this.green, this.blue, [this.alpha = 255]);

  static const PdfColor black = PdfColor(0, 0, 0);
  static const PdfColor white = PdfColor(255, 255, 255);

  factory PdfColor.fromRgb(double r, double g, double b, [double a = 1]) =>
      PdfColor(_channel(r), _channel(g), _channel(b), _channel(a));

  factory PdfColor.fromGray(double gray, [double a = 1]) {
    final c = _channel(gray);
    return PdfColor(c, c, c, _channel(a));
  }

  factory PdfColor.fromCmyk(
    double c,
    double m,
    double y,
    double k, [
    double a = 1,
  ]) {
    final cc = c.clamp(0.0, 1.0);
    final mm = m.clamp(0.0, 1.0);
    final yy = y.clamp(0.0, 1.0);
    final kk = k.clamp(0.0, 1.0);
    return PdfColor(
      _channel((1 - cc) * (1 - kk)),
      _channel((1 - mm) * (1 - kk)),
      _channel((1 - yy) * (1 - kk)),
      _channel(a),
    );
  }

  static int _channel(double value) => (value.clamp(0.0, 1.0) * 255.0).round();

  String toHex() {
    final r = red.toRadixString(16).padLeft(2, '0');
    final g = green.toRadixString(16).padLeft(2, '0');
    final b = blue.toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  @override
  bool operator ==(Object other) =>
      other is PdfColor &&
      other.red == red &&
      other.green == green &&
      other.blue == blue &&
      other.alpha == alpha;

  @override
  int get hashCode => Object.hash(red, green, blue, alpha);

  @override
  String toString() => 'PdfColor($red, $green, $blue, $alpha)';
}
