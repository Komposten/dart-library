import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf_parser/src/colorspace.dart';
import 'package:pdf_parser/src/document.dart';
import 'package:pdf_parser/src/elements.dart';
import 'package:pdf_parser/src/filters.dart';
import 'package:pdf_parser/src/font.dart';
import 'package:pdf_parser/src/geometry.dart';
import 'package:pdf_parser/src/lexer.dart';
import 'package:pdf_parser/src/objects.dart';

class BBox {
  double minX;
  double minY;
  double maxX;
  double maxY;

  BBox(this.minX, this.minY, this.maxX, this.maxY);

  factory BBox.fromPoints(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    double x4,
    double y4,
  ) {
    var minX = x1;
    var maxX = x1;
    var minY = y1;
    var maxY = y1;
    if (x2 < minX) minX = x2;
    if (x2 > maxX) maxX = x2;
    if (x3 < minX) minX = x3;
    if (x3 > maxX) maxX = x3;
    if (x4 < minX) minX = x4;
    if (x4 > maxX) maxX = x4;
    if (y2 < minY) minY = y2;
    if (y2 > maxY) maxY = y2;
    if (y3 < minY) minY = y3;
    if (y3 > maxY) maxY = y3;
    if (y4 < minY) minY = y4;
    if (y4 > maxY) maxY = y4;
    return BBox(minX, minY, maxX, maxY);
  }
}

class Glyph {
  final String text;
  final BBox bbox;
  final double originX;
  final double originY;
  final double endX;
  final double endY;
  final double dirX;
  final double dirY;
  final double fontSize;
  final PdfFont font;
  final PdfColor color;
  final int renderMode;
  final double charSpacing;
  final double wordSpacing;
  final double horizontalScale;
  final bool isWhitespace;

  const Glyph({
    required this.text,
    required this.bbox,
    required this.originX,
    required this.originY,
    required this.endX,
    required this.endY,
    required this.dirX,
    required this.dirY,
    required this.fontSize,
    required this.font,
    required this.color,
    required this.renderMode,
    required this.charSpacing,
    required this.wordSpacing,
    required this.horizontalScale,
    required this.isWhitespace,
  });
}

class LineBuilder {
  final List<Glyph> glyphs = [];
  double baseX = 0;
  double baseY = 0;
  double dirX = 1;
  double dirY = 0;
  double lastEndX = 0;
  double lastEndY = 0;
  double maxFontSize = 0;

  bool canAppend(Glyph g) {
    if (glyphs.isEmpty) return true;
    final dot = dirX * g.dirX + dirY * g.dirY;
    if (dot < 0.99) return false;
    final tolerance = math.max(math.max(maxFontSize, g.fontSize), 0.1);
    final dx = g.originX - baseX;
    final dy = g.originY - baseY;
    final perp = dx * (-dirY) + dy * dirX;
    if (perp.abs() > 0.5 * tolerance) return false;
    final gap = (g.originX - lastEndX) * dirX + (g.originY - lastEndY) * dirY;
    if (gap < -0.5 * tolerance) return false;
    if (gap > 2.5 * tolerance) return false;
    return true;
  }

  void add(Glyph g) {
    if (glyphs.isEmpty) {
      baseX = g.originX;
      baseY = g.originY;
      dirX = g.dirX;
      dirY = g.dirY;
      maxFontSize = g.fontSize;
    } else if (g.fontSize > maxFontSize) {
      maxFontSize = g.fontSize;
    }
    lastEndX = g.endX;
    lastEndY = g.endY;
    glyphs.add(g);
  }
}

class PageBuilder {
  final PdfPageInfo page;
  final List<PdfElement> elements = [];
  LineBuilder? _line;

  PageBuilder(this.page);

  void addGlyph(Glyph glyph) {
    final line = _line;
    if (line == null) {
      _line = LineBuilder()..add(glyph);
    } else if (line.canAppend(glyph)) {
      line.add(glyph);
    } else {
      _flushLine();
      _line = LineBuilder()..add(glyph);
    }
  }

  void addImage(PdfImage image) {
    _flushLine();
    elements.add(image);
  }

  void finish() {
    _flushLine();
  }

  void _flushLine() {
    final line = _line;
    _line = null;
    if (line == null || line.glyphs.isEmpty) return;

    final spans = <PdfTextSpan>[];
    PdfTextStyle? currentStyle;
    StringBuffer? currentText;
    PdfRect? currentBounds;

    void flushSpan() {
      if (currentStyle != null &&
          currentText != null &&
          currentBounds != null &&
          currentText!.isNotEmpty) {
        spans.add(
          PdfTextSpan(
            text: currentText.toString(),
            bounds: currentBounds!,
            style: currentStyle,
          ),
        );
      }
      currentText = null;
      currentBounds = null;
    }

    final glyphs = line.glyphs;
    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i];
      var insertSpace = false;
      if (i > 0) {
        final prev = glyphs[i - 1];
        if (!prev.isWhitespace && !g.isWhitespace) {
          final gap =
              (g.originX - prev.endX) * line.dirX +
              (g.originY - prev.endY) * line.dirY;
          final tolerance = math.max(math.max(prev.fontSize, g.fontSize), 0.1);
          final threshold = (_isCjk(prev.text) || _isCjk(g.text)) ? 0.8 : 0.2;
          if (gap > threshold * tolerance) insertSpace = true;
        }
      }
      if (insertSpace && currentText != null) {
        currentText!.write(' ');
      }

      final style = PdfTextStyle(
        fontName: g.font.baseFont,
        fontFamily: g.font.family,
        fontStyle: g.font.fontStyle,
        fontSize: g.fontSize,
        bold: g.font.bold,
        italic: g.font.italic,
        monospace: g.font.monospace,
        serif: g.font.serif,
        color: g.color,
        renderingMode: g.renderMode,
        characterSpacing: g.charSpacing,
        wordSpacing: g.wordSpacing,
        horizontalScale: g.horizontalScale,
      );

      if (currentStyle == null || !_sameStyle(currentStyle, style)) {
        flushSpan();
        currentStyle = style;
        currentText = StringBuffer();
        currentBounds = null;
      }

      currentText!.write(g.text);
      final pageRect = page.userRectToPage(
        g.bbox.minX,
        g.bbox.minY,
        g.bbox.maxX,
        g.bbox.maxY,
      );
      currentBounds = currentBounds == null
          ? pageRect
          : currentBounds!.union(pageRect);
    }
    flushSpan();

    if (spans.isEmpty) return;
    var lineBounds = spans.first.bounds;
    final textBuffer = StringBuffer();
    for (final span in spans) {
      lineBounds = lineBounds.union(span.bounds);
      textBuffer.write(span.text);
    }
    final text = textBuffer.toString();
    if (text.trim().isEmpty) return;
    elements.add(
      PdfTextLine(
        pageIndex: page.index,
        bounds: lineBounds,
        spans: spans,
        text: text,
      ),
    );
  }

  static bool _sameStyle(PdfTextStyle a, PdfTextStyle b) {
    return a.fontName == b.fontName &&
        a.fontFamily == b.fontFamily &&
        a.fontStyle == b.fontStyle &&
        (a.fontSize - b.fontSize).abs() < 0.01 &&
        a.bold == b.bold &&
        a.italic == b.italic &&
        a.monospace == b.monospace &&
        a.serif == b.serif &&
        a.color == b.color &&
        a.renderingMode == b.renderingMode &&
        (a.characterSpacing - b.characterSpacing).abs() < 0.001 &&
        (a.wordSpacing - b.wordSpacing).abs() < 0.001 &&
        (a.horizontalScale - b.horizontalScale).abs() < 0.001;
  }

  static bool _isCjk(String text) {
    for (final code in text.runes) {
      if ((code >= 0x2E80 && code <= 0x9FFF) ||
          (code >= 0xAC00 && code <= 0xD7AF) ||
          (code >= 0xF900 && code <= 0xFAFF) ||
          (code >= 0xFF00 && code <= 0xFFEF) ||
          (code >= 0x20000 && code <= 0x2FA1F)) {
        return true;
      }
    }
    return false;
  }
}

class GraphicsState {
  Matrix ctm = Matrix.identity;
  PdfColor fillColor = PdfColor.black;
  PdfColor strokeColor = PdfColor.black;
  PdfFont? font;
  double fontSize = 0;
  double charSpacing = 0;
  double wordSpacing = 0;
  double horizontalScale = 1;
  double leading = 0;
  double rise = 0;
  int renderMode = 0;

  GraphicsState clone() {
    return GraphicsState()
      ..ctm = ctm
      ..fillColor = fillColor
      ..strokeColor = strokeColor
      ..font = font
      ..fontSize = fontSize
      ..charSpacing = charSpacing
      ..wordSpacing = wordSpacing
      ..horizontalScale = horizontalScale
      ..leading = leading
      ..rise = rise
      ..renderMode = renderMode;
  }
}

/// Interprets a page's content streams and produces [PdfElement]s.
class ContentInterpreter {
  final PdfDocument doc;
  final PdfPageInfo page;
  final PdfTextBoundsMode textBoundsMode;
  final PageBuilder builder;

  GraphicsState state = GraphicsState();
  final List<GraphicsState> _stack = [];
  Matrix _textMatrix = Matrix.identity;
  Matrix _textLineMatrix = Matrix.identity;
  bool _inTextObject = false;
  PdfColorSpace? _fillColorSpace;
  PdfColorSpace? _strokeColorSpace;
  Map<String, Object?> _resources;
  int _depth = 0;

  ContentInterpreter(
    this.doc,
    this.page, {
    this.textBoundsMode = PdfTextBoundsMode.ascentDescent,
  }) : builder = PageBuilder(page),
       _resources = page.resources;

  /// Processes the page's content streams and returns the extracted elements.
  List<PdfElement> process() {
    if (page.contents.isEmpty) return const [];
    Uint8List content;
    if (page.contents.length == 1) {
      content = doc.decodeStream(page.contents.first).data;
    } else {
      final builder = BytesBuilder(copy: false);
      for (final stream in page.contents) {
        builder.add(doc.decodeStream(stream).data);
      }
      content = builder.takeBytes();
    }
    _processContent(content);
    builder.finish();
    return builder.elements;
  }

  void _processContent(Uint8List content) {
    final lexer = PdfLexer(content, allowRefs: false);
    final operands = <Object?>[];
    while (true) {
      lexer.skipWhitespace();
      if (lexer.isAtEnd) break;
      final before = lexer.pos;
      final token = lexer.parseValue();
      if (lexer.pos == before) {
        lexer.pos++;
        continue;
      }
      if (token is PdfKeyword) {
        final op = token.name;
        if (op == 'BI') {
          operands.clear();
          _parseInlineImage(lexer);
          continue;
        }
        _execute(op, operands);
        operands.clear();
      } else {
        operands.add(token);
      }
    }
  }

  void _execute(String op, List<Object?> operands) {
    double numAt(int i) => i < operands.length && operands[i] is num
        ? (operands[i] as num).toDouble()
        : 0.0;
    int intAt(int i) => i < operands.length && operands[i] is num
        ? (operands[i] as num).toInt()
        : 0;
    String? nameAt(int i) => i < operands.length && operands[i] is String
        ? operands[i] as String
        : null;
    PdfString? stringAt(int i) =>
        i < operands.length && operands[i] is PdfString
        ? operands[i] as PdfString
        : null;

    switch (op) {
      case 'q':
        _stack.add(state.clone());
        break;
      case 'Q':
        if (_stack.isNotEmpty) state = _stack.removeLast();
        break;
      case 'cm':
        if (operands.length >= 6) {
          state.ctm =
              state.ctm *
              Matrix(
                numAt(0),
                numAt(1),
                numAt(2),
                numAt(3),
                numAt(4),
                numAt(5),
              );
        }
        break;
      case 'gs':
        final name = nameAt(0);
        if (name != null) _applyExtGState(name);
        break;
      case 'BT':
        _inTextObject = true;
        _textMatrix = Matrix.identity;
        _textLineMatrix = Matrix.identity;
        break;
      case 'ET':
        _inTextObject = false;
        break;
      case 'Tf':
        final name = nameAt(0);
        if (name != null) {
          state.font = _getFont(name);
          state.fontSize = numAt(1);
        }
        break;
      case 'Tc':
        state.charSpacing = numAt(0);
        break;
      case 'Tw':
        state.wordSpacing = numAt(0);
        break;
      case 'Tz':
        state.horizontalScale = numAt(0) / 100.0;
        break;
      case 'TL':
        state.leading = numAt(0);
        break;
      case 'Ts':
        state.rise = numAt(0);
        break;
      case 'Tr':
        state.renderMode = intAt(0);
        break;
      case 'Td':
        _textLineMatrix =
            _textLineMatrix * Matrix.translation(numAt(0), numAt(1));
        _textMatrix = _textLineMatrix;
        break;
      case 'TD':
        state.leading = -numAt(1);
        _textLineMatrix =
            _textLineMatrix * Matrix.translation(numAt(0), numAt(1));
        _textMatrix = _textLineMatrix;
        break;
      case 'Tm':
        if (operands.length >= 6) {
          _textMatrix = Matrix(
            numAt(0),
            numAt(1),
            numAt(2),
            numAt(3),
            numAt(4),
            numAt(5),
          );
          _textLineMatrix = _textMatrix;
        }
        break;
      case 'T*':
        _nextLine();
        break;
      case 'Tj':
        final str = stringAt(0);
        if (str != null) _showString(str.bytes);
        break;
      case 'TJ':
        if (operands.isNotEmpty && operands[0] is List) {
          final array = operands[0] as List;
          for (final item in array) {
            if (item is PdfString) {
              _showString(item.bytes);
            } else if (item is num) {
              _adjustTextPosition(
                -item / 1000.0 * state.fontSize * state.horizontalScale,
              );
            }
          }
        }
        break;
      case "'":
        final str = stringAt(0);
        if (str != null) {
          _nextLine();
          _showString(str.bytes);
        }
        break;
      case '"':
        state.wordSpacing = numAt(0);
        state.charSpacing = numAt(1);
        final str = stringAt(2);
        if (str != null) {
          _nextLine();
          _showString(str.bytes);
        }
        break;
      case 'Do':
        final name = nameAt(0);
        if (name != null) _doXObject(name);
        break;
      case 'g':
        state.fillColor = PdfColor.fromGray(numAt(0));
        break;
      case 'G':
        state.strokeColor = PdfColor.fromGray(numAt(0));
        break;
      case 'rg':
        state.fillColor = PdfColor.fromRgb(numAt(0), numAt(1), numAt(2));
        break;
      case 'RG':
        state.strokeColor = PdfColor.fromRgb(numAt(0), numAt(1), numAt(2));
        break;
      case 'k':
        state.fillColor = PdfColor.fromCmyk(
          numAt(0),
          numAt(1),
          numAt(2),
          numAt(3),
        );
        break;
      case 'K':
        state.strokeColor = PdfColor.fromCmyk(
          numAt(0),
          numAt(1),
          numAt(2),
          numAt(3),
        );
        break;
      case 'cs':
        final name = nameAt(0);
        if (name != null) _fillColorSpace = _resolveColorSpace(name);
        break;
      case 'CS':
        final name = nameAt(0);
        if (name != null) _strokeColorSpace = _resolveColorSpace(name);
        break;
      case 'sc':
      case 'scn':
        state.fillColor = _colorFromOperands(_fillColorSpace, operands);
        break;
      case 'SC':
      case 'SCN':
        state.strokeColor = _colorFromOperands(_strokeColorSpace, operands);
        break;
      default:
        break;
    }
  }

  void _applyExtGState(String name) {
    final gsDictVal = doc.resolve(_resources['ExtGState']);
    if (gsDictVal is! Map) return;
    final gsVal = doc.resolve(gsDictVal[name]);
    if (gsVal is! Map) return;
    final fontVal = doc.resolve(gsVal['Font']);
    if (fontVal is List && fontVal.length >= 2) {
      final fontDict = doc.resolve(fontVal[0]);
      final size = doc.resolve(fontVal[1]);
      if (fontDict is Map && size is num) {
        state.font = doc.getFont(_asDict(fontDict), name);
        state.fontSize = size.toDouble();
      }
    }
  }

  PdfFont? _getFont(String name) {
    final fontsVal = doc.resolve(_resources['Font']);
    if (fontsVal is Map) {
      final fontVal = doc.resolve(fontsVal[name]);
      if (fontVal is Map) {
        return doc.getFont(_asDict(fontVal), name);
      }
    }
    return null;
  }

  static PdfDict _asDict(Map value) =>
      value is Map<String, Object?> ? value : value.cast<String, Object?>();

  PdfColorSpace _resolveColorSpace(String name) {
    if (name == 'DeviceGray' ||
        name == 'DeviceRGB' ||
        name == 'DeviceCMYK' ||
        name == 'G' ||
        name == 'RGB' ||
        name == 'CMYK') {
      return PdfColorSpace.parse(doc, name);
    }
    final csDictVal = doc.resolve(_resources['ColorSpace']);
    if (csDictVal is Map) {
      final val = doc.resolve(csDictVal[name]);
      if (val != null) return doc.getColorSpace(val);
    }
    return PdfColorSpace.parse(doc, name);
  }

  PdfColor _colorFromOperands(
    PdfColorSpace? colorSpace,
    List<Object?> operands,
  ) {
    final nums = <double>[];
    for (final operand in operands) {
      if (operand is num) nums.add(operand.toDouble());
    }
    if (colorSpace == null) {
      if (nums.length >= 4) {
        return PdfColor.fromCmyk(nums[0], nums[1], nums[2], nums[3]);
      }
      if (nums.length >= 3) {
        return PdfColor.fromRgb(nums[0], nums[1], nums[2]);
      }
      if (nums.isNotEmpty) return PdfColor.fromGray(nums[0]);
      return PdfColor.black;
    }
    if (colorSpace.type == PdfColorSpaceType.indexed) {
      if (nums.isEmpty) return PdfColor.black;
      final index = nums[0].round();
      final lookup = colorSpace.lookup;
      final base = colorSpace.base ?? PdfColorSpace.deviceRGB;
      if (lookup == null) return PdfColor.black;
      final baseComponents = base.components;
      final offset = index * baseComponents;
      if (offset + baseComponents > lookup.length) return PdfColor.black;
      if (base.isGray || baseComponents == 1) {
        return PdfColor.fromGray(lookup[offset] / 255.0);
      }
      if (base.isCmyk || baseComponents == 4) {
        return PdfColor.fromCmyk(
          lookup[offset] / 255.0,
          lookup[offset + 1] / 255.0,
          lookup[offset + 2] / 255.0,
          lookup[offset + 3] / 255.0,
        );
      }
      return PdfColor.fromRgb(
        lookup[offset] / 255.0,
        lookup[offset + 1] / 255.0,
        lookup[offset + 2] / 255.0,
      );
    }
    if (colorSpace.isGray) {
      return nums.isNotEmpty ? PdfColor.fromGray(nums[0]) : PdfColor.black;
    }
    if (colorSpace.isRgb) {
      return nums.length >= 3
          ? PdfColor.fromRgb(nums[0], nums[1], nums[2])
          : PdfColor.black;
    }
    if (colorSpace.isCmyk) {
      return nums.length >= 4
          ? PdfColor.fromCmyk(nums[0], nums[1], nums[2], nums[3])
          : PdfColor.black;
    }
    if (nums.length >= 4) {
      return PdfColor.fromCmyk(nums[0], nums[1], nums[2], nums[3]);
    }
    if (nums.length >= 3) {
      return PdfColor.fromRgb(nums[0], nums[1], nums[2]);
    }
    if (nums.isNotEmpty) return PdfColor.fromGray(nums[0]);
    return PdfColor.black;
  }

  void _doXObject(String name) {
    final xobjectsVal = doc.resolve(_resources['XObject']);
    if (xobjectsVal is! Map) return;
    final xobjVal = doc.resolve(xobjectsVal[name]);
    if (xobjVal is! PdfStream) return;
    final subtype = doc.resolve(xobjVal.dict['Subtype']);
    if (subtype == 'Image') {
      final image = PdfImage.fromStream(
        doc,
        xobjVal,
        pageIndex: page.index,
        bounds: _imageBounds(),
        name: name,
      );
      builder.addImage(image);
    } else if (subtype == 'Form') {
      _processForm(xobjVal);
    }
  }

  void _processForm(PdfStream form) {
    if (_depth >= 32) return;
    final savedState = state.clone();
    final savedTextMatrix = _textMatrix;
    final savedLineMatrix = _textLineMatrix;
    final savedInText = _inTextObject;
    final savedFillCs = _fillColorSpace;
    final savedStrokeCs = _strokeColorSpace;
    final savedResources = _resources;
    final savedDepth = _depth;

    final matrixVal = doc.resolve(form.dict['Matrix']);
    if (matrixVal is List && matrixVal.length >= 6) {
      final values = <double>[];
      for (var i = 0; i < 6; i++) {
        final v = doc.resolve(matrixVal[i]);
        values.add(v is num ? v.toDouble() : 0.0);
      }
      state.ctm =
          state.ctm *
          Matrix(
            values[0],
            values[1],
            values[2],
            values[3],
            values[4],
            values[5],
          );
    }
    final formResVal = doc.resolve(form.dict['Resources']);
    if (formResVal is Map) {
      _resources = formResVal.cast<String, Object?>();
    }
    _depth = savedDepth + 1;
    try {
      final content = doc.decodeStream(form).data;
      _processContent(content);
    } finally {
      state = savedState;
      _textMatrix = savedTextMatrix;
      _textLineMatrix = savedLineMatrix;
      _inTextObject = savedInText;
      _fillColorSpace = savedFillCs;
      _strokeColorSpace = savedStrokeCs;
      _resources = savedResources;
      _depth = savedDepth;
    }
  }

  PdfRect _imageBounds() {
    final ctm = state.ctm;
    final p1 = ctm.transform(0, 0);
    final p2 = ctm.transform(1, 0);
    final p3 = ctm.transform(1, 1);
    final p4 = ctm.transform(0, 1);
    final minX = math.min(math.min(p1.$1, p2.$1), math.min(p3.$1, p4.$1));
    final maxX = math.max(math.max(p1.$1, p2.$1), math.max(p3.$1, p4.$1));
    final minY = math.min(math.min(p1.$2, p2.$2), math.min(p3.$2, p4.$2));
    final maxY = math.max(math.max(p1.$2, p2.$2), math.max(p3.$2, p4.$2));
    return page.userRectToPage(minX, minY, maxX, maxY);
  }

  void _showString(Uint8List bytes) {
    final font = state.font;
    if (font == null) return;
    var offset = 0;
    while (offset < bytes.length) {
      final (code, len) = font.readCode(bytes, offset);
      final text = font.decodeCode(code);
      final w = font.widthInEm(code);
      final isWordSpace = len == 1 && code == 32;
      final tx =
          (w * state.fontSize +
              state.charSpacing +
              (isWordSpace ? state.wordSpacing : 0)) *
          state.horizontalScale;

      final textToUser = state.ctm * _textMatrix;
      final trm =
          textToUser *
          Matrix(
            state.fontSize * state.horizontalScale,
            0,
            0,
            state.fontSize,
            0,
            state.rise,
          );

      final (bottom, top) = switch (textBoundsMode) {
        PdfTextBoundsMode.ascentDescent => (font.descent, font.ascent),
        PdfTextBoundsMode.baselineFontHeight => (0.0, 1.0),
      };
      final p1 = trm.transform(0, bottom);
      final p2 = trm.transform(w, bottom);
      final p3 = trm.transform(w, top);
      final p4 = trm.transform(0, top);
      final bbox = BBox.fromPoints(
        p1.$1,
        p1.$2,
        p2.$1,
        p2.$2,
        p3.$1,
        p3.$2,
        p4.$1,
        p4.$2,
      );

      final origin = trm.transform(0, 0);
      final dirVec = trm.transformVector(1, 0);
      final dirLen = math.sqrt(dirVec.$1 * dirVec.$1 + dirVec.$2 * dirVec.$2);
      final dirX = dirLen == 0 ? 1.0 : dirVec.$1 / dirLen;
      final dirY = dirLen == 0 ? 0.0 : dirVec.$2 / dirLen;
      final advance = textToUser.transformVector(tx, 0);
      final endX = origin.$1 + advance.$1;
      final endY = origin.$2 + advance.$2;
      final effectiveFontSize =
          state.fontSize *
          math.sqrt(textToUser.c * textToUser.c + textToUser.d * textToUser.d);

      if (text.isNotEmpty) {
        builder.addGlyph(
          Glyph(
            text: text,
            bbox: bbox,
            originX: origin.$1,
            originY: origin.$2,
            endX: endX,
            endY: endY,
            dirX: dirX,
            dirY: dirY,
            fontSize: effectiveFontSize.abs(),
            font: font,
            color: state.fillColor,
            renderMode: state.renderMode,
            charSpacing: state.charSpacing,
            wordSpacing: state.wordSpacing,
            horizontalScale: state.horizontalScale,
            isWhitespace: text.trim().isEmpty,
          ),
        );
      }

      _textMatrix = _textMatrix * Matrix.translation(tx, 0);
      offset += len;
    }
  }

  void _adjustTextPosition(double tx) {
    _textMatrix = _textMatrix * Matrix.translation(tx, 0);
  }

  void _nextLine() {
    _textLineMatrix = _textLineMatrix * Matrix.translation(0, -state.leading);
    _textMatrix = _textLineMatrix;
  }

  void _parseInlineImage(PdfLexer lexer) {
    final dict = <String, Object?>{};
    while (true) {
      lexer.skipWhitespace();
      if (lexer.isAtEnd) break;
      if (lexer.matchesKeyword('ID')) {
        lexer.pos += 2;
        break;
      }
      if (lexer.peekByte() != 0x2F) {
        final before = lexer.pos;
        lexer.parseValue();
        if (lexer.pos == before) lexer.pos++;
        continue;
      }
      final key = lexer.parseName();
      lexer.skipWhitespace();
      final value = lexer.parseValue();
      dict[key] = value;
    }

    // Skip the single whitespace after ID.
    final bytes = lexer.bytes;
    if (lexer.pos < bytes.length) {
      final c = bytes[lexer.pos];
      if (c == 0x0D) {
        lexer.pos++;
        if (lexer.pos < bytes.length && bytes[lexer.pos] == 0x0A) {
          lexer.pos++;
        }
      } else if (c == 0x0A || c == 0x20 || c == 0x09) {
        lexer.pos++;
      }
    }

    final fullDict = <String, Object?>{};
    const keyMap = {
      'BPC': 'BitsPerComponent',
      'CS': 'ColorSpace',
      'D': 'Decode',
      'DP': 'DecodeParms',
      'F': 'Filter',
      'H': 'Height',
      'IM': 'ImageMask',
      'I': 'Interpolate',
      'W': 'Width',
      'L': 'Length',
    };
    for (final entry in dict.entries) {
      fullDict[keyMap[entry.key] ?? entry.key] = entry.value;
    }

    final dataStart = lexer.pos;
    int dataEnd;
    final lengthVal = fullDict['Length'];
    if (lengthVal is int &&
        lengthVal >= 0 &&
        dataStart + lengthVal <= bytes.length) {
      dataEnd = dataStart + lengthVal;
    } else {
      dataEnd = _findInlineImageEnd(bytes, dataStart, fullDict);
    }
    final data = Uint8List.sublistView(bytes, dataStart, dataEnd);
    lexer.pos = dataEnd;
    lexer.skipWhitespace();
    if (lexer.matchesKeyword('EI')) {
      lexer.pos += 2;
    }

    final stream = PdfStream(fullDict, data);
    final image = PdfImage.fromStream(
      doc,
      stream,
      pageIndex: page.index,
      bounds: _imageBounds(),
    );
    builder.addImage(image);
  }

  int _findInlineImageEnd(Uint8List bytes, int start, PdfDict dict) {
    final filters = streamFilterNames(dict, doc.resolve);
    if (filters.contains('ASCII85Decode')) {
      final idx = _indexOfAscii(bytes, '~>', start);
      if (idx >= 0) {
        var p = idx + 2;
        while (p < bytes.length && PdfLexer.isWhitespace(bytes[p])) {
          p++;
        }
        if (p + 1 < bytes.length && bytes[p] == 0x45 && bytes[p + 1] == 0x49) {
          return p;
        }
      }
    }
    if (filters.contains('ASCIIHexDecode')) {
      final idx = _indexOfAscii(bytes, '>', start);
      if (idx >= 0) {
        var p = idx + 1;
        while (p < bytes.length && PdfLexer.isWhitespace(bytes[p])) {
          p++;
        }
        if (p + 1 < bytes.length && bytes[p] == 0x45 && bytes[p + 1] == 0x49) {
          return p;
        }
      }
    }
    if (filters.contains('DCTDecode')) {
      for (var i = start; i + 1 < bytes.length; i++) {
        if (bytes[i] == 0xFF && bytes[i + 1] == 0xD9) {
          var p = i + 2;
          while (p < bytes.length && PdfLexer.isWhitespace(bytes[p])) {
            p++;
          }
          if (p + 1 < bytes.length &&
              bytes[p] == 0x45 &&
              bytes[p + 1] == 0x49) {
            return p;
          }
        }
      }
    }
    for (var i = start; i + 1 < bytes.length; i++) {
      if (bytes[i] == 0x45 && bytes[i + 1] == 0x49) {
        if (i > start && !PdfLexer.isWhitespace(bytes[i - 1])) continue;
        if (i + 2 < bytes.length && !PdfLexer.isDelimiter(bytes[i + 2])) {
          continue;
        }
        return i;
      }
    }
    return bytes.length;
  }

  int _indexOfAscii(Uint8List bytes, String pattern, int start) {
    final len = pattern.length;
    final first = pattern.codeUnitAt(0);
    final limit = bytes.length - len;
    for (var i = start; i <= limit; i++) {
      if (bytes[i] != first) continue;
      var match = true;
      for (var j = 1; j < len; j++) {
        if (bytes[i + j] != pattern.codeUnitAt(j)) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }
    return -1;
  }
}
