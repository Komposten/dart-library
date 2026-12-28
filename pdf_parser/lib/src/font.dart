import 'dart:typed_data';

import 'package:pdf_parser/src/cmap.dart';
import 'package:pdf_parser/src/document.dart';
import 'package:pdf_parser/src/objects.dart';

class _CidWidthRange {
  final int start;
  final int end;
  final double width;

  const _CidWidthRange(this.start, this.end, this.width);

  bool contains(int cid) => cid >= start && cid <= end;
}

class _CidWidths {
  final Map<int, double> _map = {};
  final List<_CidWidthRange> _ranges = [];

  void add(int cid, double width) {
    _map[cid] = width;
  }

  void addRange(int start, int end, double width) {
    if (end - start <= 256) {
      for (var cid = start; cid <= end; cid++) {
        _map[cid] = width;
      }
    } else {
      _ranges.add(_CidWidthRange(start, end, width));
    }
  }

  double? lookup(int cid) {
    final direct = _map[cid];
    if (direct != null) return direct;
    if (_ranges.isNotEmpty) {
      var lo = 0;
      var hi = _ranges.length - 1;
      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final range = _ranges[mid];
        if (cid < range.start) {
          hi = mid - 1;
        } else if (cid > range.end) {
          lo = mid + 1;
        } else {
          return range.width;
        }
      }
    }
    return null;
  }
}

/// A parsed PDF font with encoding, widths, and style metadata.
class PdfFont {
  final String resourceName;

  /// The font's BaseFont name (including any subset prefix), with any
  /// trailing style suffix removed.
  final String baseFont;

  /// A cleaned-up font family name, if available.
  final String family;

  /// The style suffix stripped from [baseFont], if any (e.g. `Bold`, `Italic`).
  final String? fontStyle;

  final bool bold;
  final bool italic;
  final bool monospace;
  final bool serif;
  final double ascent;
  final double descent;
  final bool isType0;
  final bool isType3;

  final double _widthScale;
  final List<double>? _simpleWidths;
  final int _firstChar;
  final double _missingWidth;
  final List<double>? _standardWidths;
  final List<String?>? _simpleEncoding;
  final CMap? _toUnicode;
  final CMap? _encodingCMap;
  final bool _isUcs2;
  final _CidWidths? _cidWidths;
  final double _defaultCidWidth;
  final Uint8List? _cidToGidMap;
  final PdfStream? _fontFile;
  final PdfDocument? _doc;
  Map<int, String>? _gidToUnicode;

  PdfFont._({
    required this.resourceName,
    required this.baseFont,
    required this.family,
    required this.fontStyle,
    required this.bold,
    required this.italic,
    required this.monospace,
    required this.serif,
    required this.ascent,
    required this.descent,
    required this.isType0,
    required this.isType3,
    required this._widthScale,
    required this._simpleWidths,
    required this._firstChar,
    required this._missingWidth,
    required this._standardWidths,
    required this._simpleEncoding,
    required this._toUnicode,
    required this._encodingCMap,
    required this._isUcs2,
    required this._cidWidths,
    required this._defaultCidWidth,
    required this._cidToGidMap,
    required this._fontFile,
    required this._doc,
  });

  static PdfFont parse(PdfDocument doc, PdfDict fontDict, String resourceName) {
    final subtype = doc.resolve(fontDict['Subtype']);
    final subtypeName = subtype is String ? subtype : 'Type1';
    final isType0 = subtypeName == 'Type0';
    final isType3 = subtypeName == 'Type3';

    var baseFont = doc.resolve(fontDict['BaseFont']);
    if (baseFont is! String || baseFont.isEmpty) {
      baseFont = resourceName;
    }

    PdfDict? descriptor;
    PdfDict? descendant;
    if (isType0) {
      final descendants = doc.resolve(fontDict['DescendantFonts']);
      if (descendants is List && descendants.isNotEmpty) {
        final d = doc.resolve(descendants[0]);
        if (d is Map) {
          descendant = d.cast<String, Object?>();
          final bf = doc.resolve(descendant['BaseFont']);
          if (bf is String && bf.isNotEmpty) baseFont = bf;
        }
      }
      final desc = doc.resolve(descendant?['FontDescriptor']);
      if (desc is Map) descriptor = desc.cast<String, Object?>();
    } else {
      final desc = doc.resolve(fontDict['FontDescriptor']);
      if (desc is Map) descriptor = desc.cast<String, Object?>();
    }

    final (strippedBaseFont, fontStyle) = _splitFontStyle(baseFont);
    baseFont = strippedBaseFont;

    final flagsVal = doc.resolve(descriptor?['Flags']);
    final flags = flagsVal is num ? flagsVal.toInt() : 0;
    final italicAngleVal = doc.resolve(descriptor?['ItalicAngle']);
    final italicAngle = italicAngleVal is num ? italicAngleVal.toDouble() : 0.0;
    final stemVVal = doc.resolve(descriptor?['StemV']);
    final stemV = stemVVal is num ? stemVVal.toDouble() : 0.0;
    final missingWidthVal = doc.resolve(descriptor?['MissingWidth']);
    final missingWidth = missingWidthVal is num
        ? missingWidthVal.toDouble()
        : 0.0;

    final lowerName = baseFont.toLowerCase();
    final forceBold = (flags & (1 << 18)) != 0; // bit 19
    final italicFlag = (flags & (1 << 6)) != 0; // bit 7
    final fixedPitchFlag = (flags & 1) != 0; // bit 1
    final serifFlag = (flags & 2) != 0; // bit 2
    final styleLower = fontStyle?.toLowerCase();
    final styleBold = styleLower != null && styleLower.contains('bold');
    final styleItalic =
        styleLower != null &&
        (styleLower.contains('italic') || styleLower.contains('oblique'));

    final bold =
        forceBold ||
        styleBold ||
        _containsAny(lowerName, const [
          'bold',
          'black',
          'heavy',
          'semibold',
          'demibold',
          'extrabold',
          'ultrabold',
          'demi',
          'cmbx',
          'cmssbx',
        ]) ||
        (stemV >= 120 && stemV > 0);
    final italic =
        italicFlag ||
        styleItalic ||
        italicAngle != 0 ||
        _containsAny(lowerName, const [
          'italic',
          'oblique',
          'slanted',
          'inclined',
          'cmti',
          'cmsl',
          'cmssi',
        ]);
    final monospace =
        fixedPitchFlag ||
        _containsAny(lowerName, const [
          'courier',
          'consolas',
          'monaco',
          'monospace',
          'mono',
          'menlo',
          'fixed',
          'cmtt',
        ]);
    final serif =
        serifFlag ||
        _containsAny(lowerName, const [
          'times',
          'serif',
          'georgia',
          'garamond',
          'cambria',
          'palatino',
          'minion',
          'caslon',
          'baskerville',
          'didot',
          'bodoni',
          'simsun',
          'song',
          'ming',
          'mincho',
        ]) ||
        (_containsAny(lowerName, const [
              'cmr',
              'cmbx',
              'cmti',
              'cmsl',
              'cmb',
            ]) &&
            !lowerName.contains('cmss'));

    final family = _deriveFamily(doc, descriptor, baseFont);

    var ascent = 0.8;
    var descent = -0.2;
    final ascentVal = doc.resolve(descriptor?['Ascent']);
    final descentVal = doc.resolve(descriptor?['Descent']);
    if (ascentVal is num && ascentVal > 0) {
      ascent = ascentVal.toDouble() / 1000.0;
    } else {
      ascent = _defaultAscent(lowerName);
    }
    if (descentVal is num && descentVal < 0) {
      descent = descentVal.toDouble() / 1000.0;
    } else {
      descent = _defaultDescent(lowerName);
    }

    CMap? toUnicode;
    final toUnicodeVal = doc.resolve(fontDict['ToUnicode']);
    if (toUnicodeVal is PdfStream) {
      try {
        toUnicode = CMap.parse(doc.decodeStream(toUnicodeVal).data);
      } catch (_) {
        toUnicode = null;
      }
    }

    if (isType0) {
      final encodingVal = doc.resolve(fontDict['Encoding']);
      CMap? encodingCMap;
      var isUcs2 = false;
      if (encodingVal is PdfStream) {
        try {
          encodingCMap = CMap.parse(doc.decodeStream(encodingVal).data);
        } catch (_) {
          encodingCMap = null;
        }
      } else if (encodingVal is String) {
        if (encodingVal.contains('UCS2') || encodingVal.contains('UTF16')) {
          isUcs2 = true;
        }
      }

      final cidWidths = _CidWidths();
      var defaultCidWidth = 1000.0;
      if (descendant != null) {
        final dwVal = doc.resolve(descendant['DW']);
        if (dwVal is num) defaultCidWidth = dwVal.toDouble();
        final wVal = doc.resolve(descendant['W']);
        if (wVal is List) {
          _parseCidWidths(doc, wVal, cidWidths);
        }
      }

      Uint8List? cidToGidMap;
      PdfStream? fontFile;
      if (descendant != null) {
        final mapVal = doc.resolve(descendant['CIDToGIDMap']);
        if (mapVal is PdfStream) {
          try {
            cidToGidMap = doc.decodeStream(mapVal).data;
          } catch (_) {
            cidToGidMap = null;
          }
        }
        final ff = doc.resolve(descriptor?['FontFile2']);
        if (ff is PdfStream) fontFile = ff;
      }

      return PdfFont._(
        resourceName: resourceName,
        baseFont: baseFont,
        family: family,
        fontStyle: fontStyle,
        bold: bold,
        italic: italic,
        monospace: monospace,
        serif: serif,
        ascent: ascent,
        descent: descent,
        isType0: true,
        isType3: false,
        widthScale: 0.001,
        simpleWidths: null,
        firstChar: 0,
        missingWidth: missingWidth,
        standardWidths: null,
        simpleEncoding: null,
        toUnicode: toUnicode,
        encodingCMap: encodingCMap,
        isUcs2: isUcs2,
        cidWidths: cidWidths,
        defaultCidWidth: defaultCidWidth,
        cidToGidMap: cidToGidMap,
        fontFile: fontFile,
        doc: doc,
      );
    }

    // Simple font (Type1, TrueType, Type3, MMType1).
    final firstCharVal = doc.resolve(fontDict['FirstChar']);
    final firstChar = firstCharVal is num ? firstCharVal.toInt() : 0;
    List<double>? simpleWidths;
    final widthsVal = doc.resolve(fontDict['Widths']);
    if (widthsVal is List) {
      simpleWidths = <double>[];
      for (final item in widthsVal) {
        final v = doc.resolve(item);
        simpleWidths.add(v is num ? v.toDouble() : 0.0);
      }
    }

    List<double>? standardWidths;
    if (simpleWidths == null) {
      standardWidths = _standardWidthsFor(lowerName);
    }

    var widthScale = 0.001;
    if (isType3) {
      final fm = doc.resolve(fontDict['FontMatrix']);
      if (fm is List && fm.isNotEmpty) {
        final a = doc.resolve(fm[0]);
        if (a is num && a != 0) widthScale = a.abs().toDouble();
      }
    }

    var simpleEncoding = _parseSimpleEncoding(
      doc,
      fontDict['Encoding'],
      subtypeName,
      lowerName,
    );
    if (doc.resolve(fontDict['Encoding']) == null) {
      final builtin = _parseType1BuiltinEncoding(doc, descriptor);
      if (builtin != null) simpleEncoding = builtin;
    }

    return PdfFont._(
      resourceName: resourceName,
      baseFont: baseFont,
      family: family,
      fontStyle: fontStyle,
      bold: bold,
      italic: italic,
      monospace: monospace,
      serif: serif,
      ascent: ascent,
      descent: descent,
      isType0: false,
      isType3: isType3,
      widthScale: widthScale,
      simpleWidths: simpleWidths,
      firstChar: firstChar,
      missingWidth: missingWidth,
      standardWidths: standardWidths,
      simpleEncoding: simpleEncoding,
      toUnicode: toUnicode,
      encodingCMap: null,
      isUcs2: false,
      cidWidths: null,
      defaultCidWidth: 0,
      cidToGidMap: null,
      fontFile: null,
      doc: doc,
    );
  }

  static const _styleSuffixes = [
    '-BoldItalic',
    '-BoldOblique',
    '-Bold',
    '-Italic',
    '-Oblique',
    '-Regular',
    '-Roman',
    'BoldItalic',
    'BoldOblique',
    'Bold',
    'Italic',
    'Oblique',
    'Regular',
  ];

  static (String, String?) _splitFontStyle(String name) {
    final lowerName = name.toLowerCase();
    for (final suffix in _styleSuffixes) {
      if (name.length <= suffix.length) continue;
      if (!lowerName.endsWith(suffix.toLowerCase())) continue;
      final style = name.substring(name.length - suffix.length);
      final stripped = name.substring(0, name.length - suffix.length);
      return (stripped, style.startsWith('-') ? style.substring(1) : style);
    }
    return (name, null);
  }

  static bool _containsAny(String value, List<String> needles) {
    for (final needle in needles) {
      if (value.contains(needle)) return true;
    }
    return false;
  }

  static double _defaultAscent(String lowerName) {
    if (lowerName.contains('courier')) return 0.629;
    if (lowerName.contains('times')) return 0.683;
    if (lowerName.contains('simsun') ||
        lowerName.contains('song') ||
        lowerName.contains('ming') ||
        lowerName.contains('mincho')) {
      return 0.88;
    }
    return 0.8;
  }

  static double _defaultDescent(String lowerName) {
    if (lowerName.contains('courier')) return -0.157;
    if (lowerName.contains('times')) return -0.217;
    if (lowerName.contains('simsun') ||
        lowerName.contains('song') ||
        lowerName.contains('ming') ||
        lowerName.contains('mincho')) {
      return -0.12;
    }
    return -0.2;
  }

  static String _deriveFamily(
    PdfDocument doc,
    PdfDict? descriptor,
    String baseFont,
  ) {
    final ff = doc.resolve(descriptor?['FontFamily']);
    if (ff is String && ff.trim().isNotEmpty) return ff.trim();
    var name = baseFont;
    if (name.length > 7 && name[6] == '+') {
      final prefix = name.substring(0, 6);
      if (prefix == prefix.toUpperCase()) {
        name = name.substring(7);
      }
    }
    const suffixes = [
      '-BoldItalic',
      '-BoldOblique',
      '-Bold',
      '-Italic',
      '-Oblique',
      '-Regular',
      '-Roman',
      'BoldItalic',
      'BoldOblique',
      'Bold',
      'Italic',
      'Oblique',
      'Regular',
      'PSMT',
      'MT',
      'PS',
    ];
    for (final suffix in suffixes) {
      if (name.endsWith(suffix) && name.length > suffix.length) {
        name = name.substring(0, name.length - suffix.length);
        break;
      }
    }
    const known = {
      'TimesNewRoman': 'Times New Roman',
      'CourierNew': 'Courier New',
      'Arial': 'Arial',
      'Helvetica': 'Helvetica',
      'SimSun': 'SimSun',
      'SimHei': 'SimHei',
      'MicrosoftYaHei': 'Microsoft YaHei',
      'Calibri': 'Calibri',
      'Cambria': 'Cambria',
      'Georgia': 'Georgia',
      'Verdana': 'Verdana',
      'Tahoma': 'Tahoma',
    };
    return known[name] ?? name;
  }

  static List<String?>? _parseType1BuiltinEncoding(
    PdfDocument doc,
    PdfDict? descriptor,
  ) {
    final ff = doc.resolve(descriptor?['FontFile']);
    if (ff is! PdfStream) return null;
    Uint8List data;
    try {
      data = doc.decodeStream(ff).data;
    } catch (_) {
      return null;
    }
    final text = String.fromCharCodes(data);
    final eexecIndex = text.indexOf('eexec');
    final header = eexecIndex >= 0 ? text.substring(0, eexecIndex) : text;
    final regex = RegExp(r'dup\s+(\d+)\s+/([^\s/]+)\s+put');
    final table = List<String?>.from(_standardTable);
    var found = false;
    for (final match in regex.allMatches(header)) {
      final code = int.tryParse(match.group(1) ?? '');
      final name = match.group(2);
      if (code == null || name == null || code < 0 || code > 255) continue;
      final unicode = glyphNameToUnicode(name);
      if (unicode != null) {
        table[code] = unicode;
        found = true;
      }
    }
    return found ? table : null;
  }

  static List<String?> _parseSimpleEncoding(
    PdfDocument doc,
    Object? encodingVal,
    String subtype,
    String lowerName,
  ) {
    final resolved = doc.resolve(encodingVal);
    String? baseName;
    List<Object?>? differences;
    if (resolved is String) {
      baseName = resolved;
    } else if (resolved is Map) {
      final enc = resolved.cast<String, Object?>();
      final base = doc.resolve(enc['BaseEncoding']);
      if (base is String) baseName = base;
      final diff = doc.resolve(enc['Differences']);
      if (diff is List) differences = diff;
    }
    final table = _baseEncodingTable(baseName, subtype, lowerName);
    if (differences != null) {
      var code = 0;
      for (final item in differences) {
        final v = doc.resolve(item);
        if (v is num) {
          code = v.toInt();
        } else if (v is String) {
          if (code >= 0 && code < 256) {
            table[code] = glyphNameToUnicode(v);
          }
          code++;
        }
      }
    }
    return table;
  }

  static List<String?> _baseEncodingTable(
    String? name,
    String subtype,
    String lowerName,
  ) {
    if (name == 'WinAnsiEncoding') return List<String?>.from(_winAnsiTable);
    if (name == 'MacRomanEncoding') return List<String?>.from(_macRomanTable);
    if (name == 'StandardEncoding') return List<String?>.from(_standardTable);
    if (name == 'PDFDocEncoding') return List<String?>.from(_pdfDocTable);
    if (name == 'MacExpertEncoding') return List<String?>.from(_standardTable);
    if (subtype == 'TrueType') return List<String?>.from(_winAnsiTable);
    if (lowerName.contains('symbol') || lowerName.contains('dingbat')) {
      return List<String?>.from(_winAnsiTable);
    }
    return List<String?>.from(_standardTable);
  }

  static void _parseCidWidths(
    PdfDocument doc,
    List<Object?> w,
    _CidWidths widths,
  ) {
    var i = 0;
    while (i < w.length) {
      final cVal = doc.resolve(w[i]);
      if (cVal is! num) break;
      final c = cVal.toInt();
      i++;
      if (i >= w.length) break;
      final next = doc.resolve(w[i]);
      if (next is List) {
        for (var j = 0; j < next.length; j++) {
          final wv = doc.resolve(next[j]);
          if (wv is num) widths.add(c + j, wv.toDouble());
        }
        i++;
      } else if (next is num) {
        final cLast = next.toInt();
        i++;
        if (i >= w.length) break;
        final wv = doc.resolve(w[i]);
        i++;
        if (wv is num) {
          widths.addRange(c, cLast, wv.toDouble());
        }
      } else {
        i++;
      }
    }
  }

  /// Reads a character code from [bytes] at [offset].
  (int, int) readCode(Uint8List bytes, int offset) {
    if (!isType0) {
      return (bytes[offset], 1);
    }
    if (_encodingCMap != null) {
      return _encodingCMap.readCode(bytes, offset, defaultLength: 2);
    }
    if (offset + 1 < bytes.length) {
      return ((bytes[offset] << 8) | bytes[offset + 1], 2);
    }
    return (bytes[offset], 1);
  }

  /// Decodes a character code to Unicode text.
  String decodeCode(int code) {
    if (_toUnicode != null) {
      final mapped = _toUnicode.lookupUnicode(code);
      if (mapped != null) return _expandLigature(mapped);
    }
    if (isType0) {
      if (_isUcs2) {
        return _expandLigature(String.fromCharCode(code));
      }
      final cid = _encodingCMap?.lookupCid(code) ?? code;
      final gid = _cidToGid(cid);
      final gidMap = _gidToUnicode ??= _buildGidToUnicode();
      if (gidMap != null) {
        final mapped = gidMap[gid];
        if (mapped != null) return _expandLigature(mapped);
      }
      return '\uFFFD';
    }
    final table = _simpleEncoding;
    if (table != null && code >= 0 && code < 256) {
      final mapped = table[code];
      if (mapped != null) return _expandLigature(mapped);
    }
    return _expandLigature(String.fromCharCode(code));
  }

  static String _expandLigature(String text) {
    if (text.length != 1) return text;
    switch (text.codeUnitAt(0)) {
      case 0xFB00:
        return 'ff';
      case 0xFB01:
        return 'fi';
      case 0xFB02:
        return 'fl';
      case 0xFB03:
        return 'ffi';
      case 0xFB04:
        return 'ffl';
      default:
        return text;
    }
  }

  int _cidToGid(int cid) {
    final map = _cidToGidMap;
    if (map == null) return cid;
    final index = cid * 2;
    if (index + 1 >= map.length) return cid;
    return (map[index] << 8) | map[index + 1];
  }

  Map<int, String>? _buildGidToUnicode() {
    final stream = _fontFile;
    final doc = _doc;
    if (stream == null || doc == null) return null;
    Uint8List data;
    try {
      data = doc.decodeStream(stream).data;
    } catch (_) {
      return null;
    }
    return _parseTrueTypeCmap(data);
  }

  /// Returns the glyph width in em units (1.0 = one em).
  double widthInEm(int code) {
    if (isType0) {
      final cid = _encodingCMap?.lookupCid(code) ?? code;
      final w = _cidWidths?.lookup(cid) ?? _defaultCidWidth;
      return w * 0.001;
    }
    return _simpleWidth(code) * _widthScale;
  }

  double _simpleWidth(int code) {
    final widths = _simpleWidths;
    if (widths != null) {
      final index = code - _firstChar;
      if (index >= 0 && index < widths.length) return widths[index];
      return _missingWidth > 0 ? _missingWidth : 0;
    }
    final standard = _standardWidths;
    if (standard != null && code >= 0 && code < 256) {
      return standard[code];
    }
    return _missingWidth > 0 ? _missingWidth : 500;
  }

  static List<double>? _standardWidthsFor(String lowerName) {
    if (lowerName.contains('courier')) {
      return List<double>.filled(256, 600);
    }
    if (lowerName.contains('helvetica') || lowerName.contains('arial')) {
      return _helveticaWidths;
    }
    if (lowerName.contains('times')) {
      return _timesWidths;
    }
    if (lowerName.contains('symbol') || lowerName.contains('dingbat')) {
      return List<double>.filled(256, 600);
    }
    return null;
  }
}

/// Maps a glyph name (from a font's `/Differences` array) to Unicode.
String? glyphNameToUnicode(String name) {
  if (name.isEmpty) return null;
  if (name.startsWith('uni') && name.length >= 7) {
    final hex = name.substring(3);
    if (hex.length % 4 == 0) {
      final buffer = StringBuffer();
      var ok = true;
      for (var i = 0; i < hex.length; i += 4) {
        final code = int.tryParse(hex.substring(i, i + 4), radix: 16);
        if (code == null) {
          ok = false;
          break;
        }
        buffer.writeCharCode(code);
      }
      if (ok) return buffer.toString();
    }
  }
  if (name.startsWith('u') && name.length >= 5 && name.length <= 7) {
    final code = int.tryParse(name.substring(1), radix: 16);
    if (code != null) return String.fromCharCode(code);
  }
  final mapped = _glyphNames[name];
  if (mapped != null) return mapped;
  if (name.length == 1) return name;
  return null;
}

const Map<String, String> _glyphNames = {
  'space': ' ',
  'nbspace': '\u00A0',
  'nonbreakingspace': '\u00A0',
  'exclam': '!',
  'quotedbl': '"',
  'numbersign': '#',
  'dollar': r'$',
  'percent': '%',
  'ampersand': '&',
  'quotesingle': "'",
  'parenleft': '(',
  'parenright': ')',
  'asterisk': '*',
  'plus': '+',
  'comma': ',',
  'hyphen': '-',
  'period': '.',
  'slash': '/',
  'zero': '0',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'colon': ':',
  'semicolon': ';',
  'less': '<',
  'equal': '=',
  'greater': '>',
  'question': '?',
  'at': '@',
  'bracketleft': '[',
  'backslash': r'\',
  'bracketright': ']',
  'asciicircum': '^',
  'underscore': '_',
  'grave': '`',
  'braceleft': '{',
  'bar': '|',
  'braceright': '}',
  'asciitilde': '~',
  'exclamdown': '\u00A1',
  'cent': '\u00A2',
  'sterling': '\u00A3',
  'currency': '\u00A4',
  'yen': '\u00A5',
  'brokenbar': '\u00A6',
  'section': '\u00A7',
  'dieresis': '\u00A8',
  'copyright': '\u00A9',
  'ordfeminine': '\u00AA',
  'guillemotleft': '\u00AB',
  'logicalnot': '\u00AC',
  'registered': '\u00AE',
  'macron': '\u00AF',
  'degree': '\u00B0',
  'plusminus': '\u00B1',
  'twosuperior': '\u00B2',
  'threesuperior': '\u00B3',
  'acute': '\u00B4',
  'mu': '\u00B5',
  'paragraph': '\u00B6',
  'periodcentered': '\u00B7',
  'cedilla': '\u00B8',
  'onesuperior': '\u00B9',
  'ordmasculine': '\u00BA',
  'guillemotright': '\u00BB',
  'onequarter': '\u00BC',
  'onehalf': '\u00BD',
  'threequarters': '\u00BE',
  'questiondown': '\u00BF',
  'Agrave': '\u00C0',
  'Aacute': '\u00C1',
  'Acircumflex': '\u00C2',
  'Atilde': '\u00C3',
  'Adieresis': '\u00C4',
  'Aring': '\u00C5',
  'AE': '\u00C6',
  'Ccedilla': '\u00C7',
  'Egrave': '\u00C8',
  'Eacute': '\u00C9',
  'Ecircumflex': '\u00CA',
  'Edieresis': '\u00CB',
  'Igrave': '\u00CC',
  'Iacute': '\u00CD',
  'Icircumflex': '\u00CE',
  'Idieresis': '\u00CF',
  'Eth': '\u00D0',
  'Ntilde': '\u00D1',
  'Ograve': '\u00D2',
  'Oacute': '\u00D3',
  'Ocircumflex': '\u00D4',
  'Otilde': '\u00D5',
  'Odieresis': '\u00D6',
  'multiply': '\u00D7',
  'Oslash': '\u00D8',
  'Ugrave': '\u00D9',
  'Uacute': '\u00DA',
  'Ucircumflex': '\u00DB',
  'Udieresis': '\u00DC',
  'Yacute': '\u00DD',
  'Thorn': '\u00DE',
  'germandbls': '\u00DF',
  'agrave': '\u00E0',
  'aacute': '\u00E1',
  'acircumflex': '\u00E2',
  'atilde': '\u00E3',
  'adieresis': '\u00E4',
  'aring': '\u00E5',
  'ae': '\u00E6',
  'ccedilla': '\u00E7',
  'egrave': '\u00E8',
  'eacute': '\u00E9',
  'ecircumflex': '\u00EA',
  'edieresis': '\u00EB',
  'igrave': '\u00EC',
  'iacute': '\u00ED',
  'icircumflex': '\u00EE',
  'idieresis': '\u00EF',
  'eth': '\u00F0',
  'ntilde': '\u00F1',
  'ograve': '\u00F2',
  'oacute': '\u00F3',
  'ocircumflex': '\u00F4',
  'otilde': '\u00F5',
  'odieresis': '\u00F6',
  'divide': '\u00F7',
  'oslash': '\u00F8',
  'ugrave': '\u00F9',
  'uacute': '\u00FA',
  'ucircumflex': '\u00FB',
  'udieresis': '\u00FC',
  'yacute': '\u00FD',
  'thorn': '\u00FE',
  'ydieresis': '\u00FF',
  'quoteleft': '\u2018',
  'quoteright': '\u2019',
  'quotedblleft': '\u201C',
  'quotedblright': '\u201D',
  'quotesinglbase': '\u201A',
  'quotedblbase': '\u201E',
  'endash': '\u2013',
  'emdash': '\u2014',
  'bullet': '\u2022',
  'ellipsis': '\u2026',
  'dagger': '\u2020',
  'daggerdbl': '\u2021',
  'perthousand': '\u2030',
  'guilsinglleft': '\u2039',
  'guilsinglright': '\u203A',
  'trademark': '\u2122',
  'Euro': '\u20AC',
  'florin': '\u0192',
  'fraction': '\u2044',
  'minus': '\u2212',
  'fi': '\uFB01',
  'fl': '\uFB02',
  'ff': '\uFB00',
  'ffi': '\uFB03',
  'ffl': '\uFB04',
  'dotlessi': '\u0131',
  'Lslash': '\u0141',
  'lslash': '\u0142',
  'OE': '\u0152',
  'oe': '\u0153',
  'Scaron': '\u0160',
  'scaron': '\u0161',
  'Zcaron': '\u017D',
  'zcaron': '\u017E',
  'Ydieresis': '\u0178',
  'sfthyphen': '\u00AD',
  'softhyphen': '\u00AD',
  'arrowright': '\u2192',
  'arrowleft': '\u2190',
  'arrowup': '\u2191',
  'arrowdown': '\u2193',
  'bulletoperator': '\u2219',
  'circle': '\u25CB',
  'filledbox': '\u25A0',
  'H18533': '\u25CF',
  'H18543': '\u25AA',
  'H18551': '\u25AB',
  'H22073': '\u25A1',
};

List<String?> _buildAsciiTable() {
  final table = List<String?>.filled(256, null);
  for (var i = 0x20; i <= 0x7E; i++) {
    table[i] = String.fromCharCode(i);
  }
  for (var i = 0xA0; i <= 0xFF; i++) {
    table[i] = String.fromCharCode(i);
  }
  return table;
}

final List<String?> _winAnsiTable = () {
  final table = _buildAsciiTable();
  const special = <int, String>{
    0x80: '\u20AC',
    0x82: '\u201A',
    0x83: '\u0192',
    0x84: '\u201E',
    0x85: '\u2026',
    0x86: '\u2020',
    0x87: '\u2021',
    0x88: '\u02C6',
    0x89: '\u2030',
    0x8A: '\u0160',
    0x8B: '\u2039',
    0x8C: '\u0152',
    0x8E: '\u017D',
    0x91: '\u2018',
    0x92: '\u2019',
    0x93: '\u201C',
    0x94: '\u201D',
    0x95: '\u2022',
    0x96: '\u2013',
    0x97: '\u2014',
    0x98: '\u02DC',
    0x99: '\u2122',
    0x9A: '\u0161',
    0x9B: '\u203A',
    0x9C: '\u0153',
    0x9E: '\u017E',
    0x9F: '\u0178',
  };
  special.forEach((code, value) => table[code] = value);
  return table;
}();

final List<String?> _macRomanTable = () {
  final table = _buildAsciiTable();
  const high = <int, String>{
    0x80: '\u00C4',
    0x81: '\u00C5',
    0x82: '\u00C7',
    0x83: '\u00C9',
    0x84: '\u00D1',
    0x85: '\u00D6',
    0x86: '\u00DC',
    0x87: '\u00E1',
    0x88: '\u00E0',
    0x89: '\u00E2',
    0x8A: '\u00E4',
    0x8B: '\u00E3',
    0x8C: '\u00E5',
    0x8D: '\u00E7',
    0x8E: '\u00E9',
    0x8F: '\u00E8',
    0x90: '\u00EA',
    0x91: '\u00EB',
    0x92: '\u00ED',
    0x93: '\u00EC',
    0x94: '\u00EE',
    0x95: '\u00EF',
    0x96: '\u00F1',
    0x97: '\u00F3',
    0x98: '\u00F2',
    0x99: '\u00F4',
    0x9A: '\u00F6',
    0x9B: '\u00F5',
    0x9C: '\u00FA',
    0x9D: '\u00F9',
    0x9E: '\u00FB',
    0x9F: '\u00FC',
    0xA0: '\u2020',
    0xA1: '\u00B0',
    0xA2: '\u00A2',
    0xA3: '\u00A3',
    0xA4: '\u00A7',
    0xA5: '\u2022',
    0xA6: '\u00B6',
    0xA7: '\u00DF',
    0xA8: '\u00AE',
    0xA9: '\u00A9',
    0xAA: '\u2122',
    0xAB: '\u00B4',
    0xAC: '\u00A8',
    0xAD: '\u2260',
    0xAE: '\u00C6',
    0xAF: '\u00D8',
    0xB0: '\u221E',
    0xB1: '\u00B1',
    0xB2: '\u2264',
    0xB3: '\u2265',
    0xB4: '\u00A5',
    0xB5: '\u00B5',
    0xB6: '\u2202',
    0xB7: '\u03A3',
    0xB8: '\u03A0',
    0xB9: '\u03C0',
    0xBA: '\u222B',
    0xBB: '\u00AA',
    0xBC: '\u00BA',
    0xBD: '\u03A9',
    0xBE: '\u00E6',
    0xBF: '\u00F8',
    0xC0: '\u00BF',
    0xC1: '\u00A1',
    0xC2: '\u00AC',
    0xC3: '\u221A',
    0xC4: '\u0192',
    0xC5: '\u2248',
    0xC6: '\u2206',
    0xC7: '\u00AB',
    0xC8: '\u00BB',
    0xC9: '\u2026',
    0xCA: '\u00A0',
    0xCB: '\u00C0',
    0xCC: '\u00C3',
    0xCD: '\u00D5',
    0xCE: '\u0152',
    0xCF: '\u0153',
    0xD0: '\u2013',
    0xD1: '\u2014',
    0xD2: '\u201C',
    0xD3: '\u201D',
    0xD4: '\u2018',
    0xD5: '\u2019',
    0xD6: '\u00F7',
    0xD7: '\u25CA',
    0xD8: '\u00FF',
    0xD9: '\u0178',
    0xDA: '\u2044',
    0xDB: '\u20AC',
    0xDC: '\u2039',
    0xDD: '\u203A',
    0xDE: '\uFB01',
    0xDF: '\uFB02',
    0xE0: '\u2021',
    0xE1: '\u00B7',
    0xE2: '\u201A',
    0xE3: '\u201E',
    0xE4: '\u2030',
    0xE5: '\u00C2',
    0xE6: '\u00CA',
    0xE7: '\u00C1',
    0xE8: '\u00CB',
    0xE9: '\u00C8',
    0xEA: '\u00CD',
    0xEB: '\u00CE',
    0xEC: '\u00CF',
    0xED: '\u00CC',
    0xEE: '\u00D3',
    0xEF: '\u00D4',
    0xF0: '\uF8FF',
    0xF1: '\u00D2',
    0xF2: '\u00DA',
    0xF3: '\u00DB',
    0xF4: '\u00D9',
    0xF5: '\u0131',
    0xF6: '\u02C6',
    0xF7: '\u02DC',
    0xF8: '\u00AF',
    0xF9: '\u02D8',
    0xFA: '\u02D9',
    0xFB: '\u02DA',
    0xFC: '\u00B8',
    0xFD: '\u02DD',
    0xFE: '\u02DB',
    0xFF: '\u02C7',
  };
  high.forEach((code, value) => table[code] = value);
  return table;
}();

final List<String?> _standardTable = () {
  final table = _buildAsciiTable();
  const special = <int, String>{
    0xA1: '\u00A1',
    0xA2: '\u00A2',
    0xA3: '\u00A3',
    0xA4: '\u2044',
    0xA5: '\u00A5',
    0xA6: '\u0192',
    0xA7: '\u00A7',
    0xA8: '\u00A4',
    0xA9: "'",
    0xAA: '\u201C',
    0xAB: '\u00AB',
    0xAC: '\u2039',
    0xAD: '\u203A',
    0xAE: '\uFB01',
    0xAF: '\uFB02',
    0xB1: '\u2013',
    0xB2: '\u2020',
    0xB3: '\u2021',
    0xB4: '\u00B7',
    0xB6: '\u00B6',
    0xB7: '\u2022',
    0xB8: '\u201A',
    0xB9: '\u201E',
    0xBA: '\u201D',
    0xBB: '\u00BB',
    0xBC: '\u2026',
    0xBD: '\u2030',
    0xBF: '\u00BF',
    0xC1: '`',
    0xC2: '\u00B4',
    0xC3: '\u02C6',
    0xC4: '\u02DC',
    0xC5: '\u00AF',
    0xC6: '\u02D8',
    0xC7: '\u02D9',
    0xC8: '\u00A8',
    0xCA: '\u02DA',
    0xCB: '\u00B8',
    0xCD: '\u02DD',
    0xCE: '\u02DB',
    0xCF: '\u02C7',
    0xD0: '\u2014',
    0xE1: '\u00C6',
    0xE3: '\u00AA',
    0xE8: '\u0141',
    0xE9: '\u00D8',
    0xEA: '\u0152',
    0xEB: '\u00BA',
    0xF1: '\u00E6',
    0xF5: '\u0131',
    0xF8: '\u0142',
    0xF9: '\u00F8',
    0xFA: '\u0153',
    0xFB: '\u00DF',
  };
  special.forEach((code, value) => table[code] = value);
  return table;
}();

final List<String?> _pdfDocTable = () {
  final table = _buildAsciiTable();
  const special = <int, String>{
    0x80: '\u2022',
    0x81: '\u2020',
    0x82: '\u2021',
    0x83: '\u2026',
    0x84: '\u2014',
    0x85: '\u2013',
    0x86: '\u0192',
    0x87: '\u2044',
    0x88: '\u2039',
    0x89: '\u203A',
    0x8A: '\u2212',
    0x8B: '\u2030',
    0x8C: '\u201E',
    0x8D: '\u201C',
    0x8E: '\u201D',
    0x8F: '\u2018',
    0x90: '\u2019',
    0x91: '\u201A',
    0x92: '\u2122',
    0x93: '\uFB01',
    0x94: '\uFB02',
    0x95: '\u0141',
    0x96: '\u0152',
    0x97: '\u0160',
    0x98: '\u0178',
    0x99: '\u017D',
    0x9A: '\u0131',
    0x9B: '\u0142',
    0x9C: '\u0153',
    0x9D: '\u0161',
    0x9E: '\u017E',
  };
  special.forEach((code, value) => table[code] = value);
  return table;
}();

final List<double> _helveticaWidths = () {
  final w = List<double>.filled(256, 556);
  const values = <int, double>{
    32: 278,
    33: 278,
    34: 355,
    35: 556,
    36: 556,
    37: 889,
    38: 667,
    39: 191,
    40: 333,
    41: 333,
    42: 389,
    43: 584,
    44: 278,
    45: 333,
    46: 278,
    47: 278,
    58: 278,
    59: 278,
    60: 584,
    61: 584,
    62: 584,
    63: 556,
    64: 1015,
    65: 667,
    66: 667,
    67: 722,
    68: 722,
    69: 667,
    70: 611,
    71: 778,
    72: 722,
    73: 278,
    74: 500,
    75: 667,
    76: 556,
    77: 833,
    78: 722,
    79: 778,
    80: 667,
    81: 778,
    82: 722,
    83: 667,
    84: 611,
    85: 722,
    86: 667,
    87: 944,
    88: 667,
    89: 667,
    90: 611,
    91: 278,
    92: 278,
    93: 278,
    94: 469,
    95: 556,
    96: 333,
    97: 556,
    98: 556,
    99: 500,
    100: 556,
    101: 556,
    102: 278,
    103: 556,
    104: 556,
    105: 222,
    106: 222,
    107: 500,
    108: 222,
    109: 833,
    110: 556,
    111: 556,
    112: 556,
    113: 556,
    114: 333,
    115: 500,
    116: 278,
    117: 556,
    118: 500,
    119: 722,
    120: 500,
    121: 500,
    122: 500,
    123: 334,
    124: 260,
    125: 334,
    126: 584,
  };
  for (var i = 48; i <= 57; i++) {
    w[i] = 556;
  }
  values.forEach((code, value) => w[code] = value);
  return w;
}();

Map<int, String>? _parseTrueTypeCmap(Uint8List data) {
  if (data.length < 12) return null;
  final bd = ByteData.sublistView(data);
  final numTables = bd.getUint16(4, Endian.big);
  int? cmapOffset;
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    if (rec + 16 > data.length) break;
    if (data[rec] == 0x63 &&
        data[rec + 1] == 0x6D &&
        data[rec + 2] == 0x61 &&
        data[rec + 3] == 0x70) {
      cmapOffset = bd.getUint32(rec + 8, Endian.big);
      break;
    }
  }
  if (cmapOffset == null || cmapOffset + 4 > data.length) return null;
  final numSubtables = bd.getUint16(cmapOffset + 2, Endian.big);
  int? format12Offset;
  int? format4Offset;
  for (var i = 0; i < numSubtables; i++) {
    final rec = cmapOffset + 4 + i * 8;
    if (rec + 8 > data.length) break;
    final platform = bd.getUint16(rec, Endian.big);
    final encoding = bd.getUint16(rec + 2, Endian.big);
    final subOffset = cmapOffset + bd.getUint32(rec + 4, Endian.big);
    if (subOffset + 2 > data.length) continue;
    final format = bd.getUint16(subOffset, Endian.big);
    final isUnicode =
        platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
    if (!isUnicode) continue;
    if (format == 12 && format12Offset == null) {
      format12Offset = subOffset;
    } else if (format == 4 && format4Offset == null) {
      format4Offset = subOffset;
    }
  }
  final map = <int, String>{};
  if (format12Offset != null) {
    _parseCmapFormat12(bd, format12Offset, map);
  } else if (format4Offset != null) {
    _parseCmapFormat4(bd, data, format4Offset, map);
  }
  return map.isEmpty ? null : map;
}

void _parseCmapFormat12(ByteData bd, int offset, Map<int, String> map) {
  if (offset + 16 > bd.lengthInBytes) return;
  final nGroups = bd.getUint32(offset + 12, Endian.big);
  var pos = offset + 16;
  for (var i = 0; i < nGroups; i++) {
    if (pos + 12 > bd.lengthInBytes) break;
    final start = bd.getUint32(pos, Endian.big);
    final end = bd.getUint32(pos + 4, Endian.big);
    final startGid = bd.getUint32(pos + 8, Endian.big);
    pos += 12;
    if (end < start || end > 0x10FFFF) continue;
    for (var c = start; c <= end; c++) {
      final gid = startGid + (c - start);
      if (gid != 0 && !map.containsKey(gid)) {
        map[gid] = String.fromCharCode(c);
      }
    }
  }
}

void _parseCmapFormat4(
  ByteData bd,
  Uint8List data,
  int offset,
  Map<int, String> map,
) {
  if (offset + 14 > data.length) return;
  final segCountX2 = bd.getUint16(offset + 6, Endian.big);
  final segCount = segCountX2 ~/ 2;
  if (segCount <= 0) return;
  final endCodeOffset = offset + 14;
  final startCodeOffset = endCodeOffset + segCount * 2 + 2;
  final idDeltaOffset = startCodeOffset + segCount * 2;
  final idRangeOffsetOffset = idDeltaOffset + segCount * 2;
  if (idRangeOffsetOffset + segCount * 2 > data.length) return;
  for (var seg = 0; seg < segCount; seg++) {
    final endCode = bd.getUint16(endCodeOffset + seg * 2, Endian.big);
    final startCode = bd.getUint16(startCodeOffset + seg * 2, Endian.big);
    final idDelta = bd.getInt16(idDeltaOffset + seg * 2, Endian.big);
    final idRangeOffset = bd.getUint16(
      idRangeOffsetOffset + seg * 2,
      Endian.big,
    );
    if (startCode == 0xFFFF && endCode == 0xFFFF) continue;
    for (var c = startCode; c <= endCode; c++) {
      if (c == 0xFFFF) break;
      int gid;
      if (idRangeOffset == 0) {
        gid = (c + idDelta) & 0xFFFF;
      } else {
        final index =
            idRangeOffsetOffset + seg * 2 + idRangeOffset + (c - startCode) * 2;
        if (index + 1 >= data.length) break;
        gid = bd.getUint16(index, Endian.big);
        if (gid != 0) gid = (gid + idDelta) & 0xFFFF;
      }
      if (gid != 0 && !map.containsKey(gid)) {
        map[gid] = String.fromCharCode(c);
      }
    }
  }
}

final List<double> _timesWidths = () {
  final w = List<double>.filled(256, 500);
  const values = <int, double>{
    32: 250,
    33: 333,
    34: 408,
    35: 500,
    36: 500,
    37: 833,
    38: 778,
    39: 180,
    40: 333,
    41: 333,
    42: 500,
    43: 564,
    44: 250,
    45: 333,
    46: 250,
    47: 278,
    58: 278,
    59: 278,
    60: 564,
    61: 564,
    62: 564,
    63: 444,
    64: 921,
    65: 722,
    66: 667,
    67: 667,
    68: 722,
    69: 611,
    70: 556,
    71: 722,
    72: 722,
    73: 333,
    74: 389,
    75: 722,
    76: 611,
    77: 889,
    78: 722,
    79: 722,
    80: 556,
    81: 722,
    82: 667,
    83: 556,
    84: 611,
    85: 722,
    86: 722,
    87: 944,
    88: 722,
    89: 722,
    90: 611,
    91: 333,
    92: 278,
    93: 333,
    94: 469,
    95: 500,
    96: 333,
    97: 444,
    98: 500,
    99: 444,
    100: 500,
    101: 444,
    102: 333,
    103: 500,
    104: 500,
    105: 278,
    106: 278,
    107: 500,
    108: 278,
    109: 778,
    110: 500,
    111: 500,
    112: 500,
    113: 500,
    114: 333,
    115: 389,
    116: 278,
    117: 500,
    118: 500,
    119: 722,
    120: 500,
    121: 500,
    122: 444,
    123: 480,
    124: 200,
    125: 480,
    126: 541,
  };
  for (var i = 48; i <= 57; i++) {
    w[i] = 500;
  }
  values.forEach((code, value) => w[code] = value);
  return w;
}();
