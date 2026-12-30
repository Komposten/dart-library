import 'dart:collection';
import 'dart:typed_data';

import 'package:pdf_parser/src/colorspace.dart';
import 'package:pdf_parser/src/errors.dart';
import 'package:pdf_parser/src/filters.dart';
import 'package:pdf_parser/src/font.dart';
import 'package:pdf_parser/src/geometry.dart';
import 'package:pdf_parser/src/lexer.dart';
import 'package:pdf_parser/src/objects.dart';

enum _XrefType { free, uncompressed, compressed }

class _XrefEntry {
  final _XrefType type;
  final int offset;
  final int generation;
  final int objStmNumber;
  final int index;

  const _XrefEntry._(
    this.type,
    this.offset,
    this.generation,
    this.objStmNumber,
    this.index,
  );

  factory _XrefEntry.free() => const _XrefEntry._(_XrefType.free, 0, 0, 0, 0);

  factory _XrefEntry.uncompressed(int offset, int generation) =>
      _XrefEntry._(_XrefType.uncompressed, offset, generation, 0, 0);

  factory _XrefEntry.compressed(int objStmNumber, int index) =>
      _XrefEntry._(_XrefType.compressed, 0, 0, objStmNumber, index);
}

class _XrefSection {
  final Map<int, _XrefEntry> entries;
  final PdfDict? trailer;

  const _XrefSection(this.entries, this.trailer);
}

class _ObjStm {
  final Uint8List data;
  final List<int> objectNumbers;
  final Map<int, int> offsets;
  final Map<int, Object?> cache = {};

  _ObjStm(this.data, this.objectNumbers, this.offsets);

  Object? getObject(int index, PdfDocument doc) {
    if (index < 0 || index >= objectNumbers.length) return null;
    final objNum = objectNumbers[index];
    if (cache.containsKey(objNum)) return cache[objNum];
    final offset = offsets[objNum];
    if (offset == null) return null;
    final lexer = PdfLexer(data, pos: offset, allowRefs: true);
    final value = lexer.parseValue();
    cache[objNum] = value;
    return value;
  }
}

class _Inherited {
  final List<double>? mediaBox;
  final List<double>? cropBox;
  final PdfDict? resources;
  final int? rotation;
  final double? userUnit;

  const _Inherited({
    this.mediaBox,
    this.cropBox,
    this.resources,
    this.rotation,
    this.userUnit,
  });
}

/// Information about a single page.
class PdfPageInfo {
  final int index;
  final PdfDict dict;
  final PdfDict resources;
  final List<double> mediaBox;
  final List<double> cropBox;
  final int rotation;
  final double userUnit;
  final List<PdfStream> contents;

  const PdfPageInfo({
    required this.index,
    required this.dict,
    required this.resources,
    required this.mediaBox,
    required this.cropBox,
    required this.rotation,
    required this.userUnit,
    required this.contents,
  });

  double get unrotatedWidth => (cropBox[2] - cropBox[0]) * userUnit;
  double get unrotatedHeight => (cropBox[3] - cropBox[1]) * userUnit;

  /// Visible page size after rotation, in PDF points.
  PdfSize get size => (rotation == 90 || rotation == 270)
      ? PdfSize(unrotatedHeight, unrotatedWidth)
      : PdfSize(unrotatedWidth, unrotatedHeight);

  /// Transforms a point from PDF user space to top-left page space.
  (double, double) userToPage(double x, double y) {
    final x0 = cropBox[0];
    final y0 = cropBox[1];
    final px = (x - x0) * userUnit;
    final py = (y - y0) * userUnit;
    final pw = unrotatedWidth;
    final ph = unrotatedHeight;
    switch (rotation) {
      case 90:
        return (py, px);
      case 180:
        return (pw - px, py);
      case 270:
        return (ph - py, pw - px);
      default:
        return (px, ph - py);
    }
  }

  /// Transforms an axis-aligned user-space rectangle to a top-left page rect.
  PdfRect userRectToPage(double minX, double minY, double maxX, double maxY) {
    final p1 = userToPage(minX, minY);
    final p2 = userToPage(maxX, minY);
    final p3 = userToPage(maxX, maxY);
    final p4 = userToPage(minX, maxY);
    final left = _min4(p1.$1, p2.$1, p3.$1, p4.$1);
    final top = _min4(p1.$2, p2.$2, p3.$2, p4.$2);
    final right = _max4(p1.$1, p2.$1, p3.$1, p4.$1);
    final bottom = _max4(p1.$2, p2.$2, p3.$2, p4.$2);
    return PdfRect(left, top, right, bottom);
  }

  static double _min4(double a, double b, double c, double d) {
    var m = a;
    if (b < m) m = b;
    if (c < m) m = c;
    if (d < m) m = d;
    return m;
  }

  static double _max4(double a, double b, double c, double d) {
    var m = a;
    if (b > m) m = b;
    if (c > m) m = c;
    if (d > m) m = d;
    return m;
  }
}

/// A parsed PDF document.
///
/// This class handles cross-reference tables/streams, object streams, object
/// caching, stream decoding, and the page tree. It is used internally by
/// `PdfExtractor`.
class PdfDocument {
  final Uint8List bytes;

  final Map<int, _XrefEntry> _xref = {};
  final Map<int, Object?> _objectCache = {};
  final Map<int, _ObjStm> _objStmCache = {};
  final Set<int> _loading = {};
  final Map<PdfDict, PdfFont> _fontCache = {};
  final Map<Object?, PdfColorSpace> _colorSpaceCache = {};

  PdfDict? _trailer;
  PdfDict? _catalog;
  List<PdfPageInfo>? _pages;

  PdfDocument(this.bytes) {
    _parse();
  }

  void _parse() {
    final startXref = _findStartXref();
    if (startXref >= 0) {
      try {
        _parseXrefChain(startXref);
      } catch (_) {
        _xref.clear();
        _trailer = null;
      }
    }
    if (_trailer?['Encrypt'] != null) {
      throw const PdfEncryptedException();
    }
    var needScan =
        _xref.isEmpty || _trailer == null || _trailer!['Root'] == null;
    if (!needScan) {
      final root = resolve(_trailer!['Root']);
      if (root is! Map ||
          (root['Type'] != 'Catalog' && root['Pages'] == null)) {
        needScan = true;
      }
    }
    if (needScan) {
      _xref.clear();
      _objectCache.clear();
      _objStmCache.clear();
      _trailer = null;
      _scanForObjects();
    }
    if (_trailer?['Encrypt'] != null) {
      throw const PdfEncryptedException();
    }
    if (_trailer == null || _trailer!['Root'] == null) {
      throw const PdfFormatException('Could not find PDF catalog');
    }
  }

  int _findStartXref() {
    final pos = _lastIndexOfAscii('startxref', bytes.length - 1);
    if (pos < 0) return -1;
    final lexer = PdfLexer(bytes, pos: pos + 9);
    try {
      lexer.skipWhitespace();
      return lexer.readInt();
    } catch (_) {
      return -1;
    }
  }

  int _lastIndexOfAscii(String pattern, int start) {
    if (bytes.isEmpty) return -1;
    final len = pattern.length;
    final first = pattern.codeUnitAt(0);
    final maxStart = start.clamp(0, bytes.length - 1);
    for (var i = maxStart - len + 1; i >= 0; i--) {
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

  void _parseXrefChain(int offset) {
    final visited = <int>{};
    int? current = offset;
    PdfDict? firstTrailer;
    while (current != null &&
        current >= 0 &&
        current < bytes.length &&
        !visited.contains(current)) {
      visited.add(current);
      _XrefSection section;
      try {
        section = _parseXrefAt(current);
      } catch (_) {
        break;
      }
      for (final entry in section.entries.entries) {
        _xref.putIfAbsent(entry.key, () => entry.value);
      }
      firstTrailer ??= section.trailer;
      final trailer = section.trailer;
      if (trailer == null) break;
      final xrefStm = trailer['XRefStm'];
      if (xrefStm is int &&
          xrefStm >= 0 &&
          xrefStm < bytes.length &&
          !visited.contains(xrefStm)) {
        visited.add(xrefStm);
        try {
          final hybrid = _parseXrefAt(xrefStm);
          for (final entry in hybrid.entries.entries) {
            _xref.putIfAbsent(entry.key, () => entry.value);
          }
        } catch (_) {
          // Ignore a broken hybrid xref stream.
        }
      }
      final prev = trailer['Prev'];
      if (prev is int) {
        current = prev;
      } else {
        break;
      }
    }
    _trailer = firstTrailer;
  }

  _XrefSection _parseXrefAt(int offset) {
    final lexer = PdfLexer(bytes, pos: offset);
    lexer.skipWhitespace();
    if (lexer.matchesKeyword('xref')) {
      return _parseClassicXref(lexer);
    }
    return _parseXrefStream(lexer);
  }

  _XrefSection _parseClassicXref(PdfLexer lexer) {
    lexer.pos += 4; // xref
    final entries = <int, _XrefEntry>{};
    PdfDict? trailer;
    while (true) {
      lexer.skipWhitespace();
      if (lexer.isAtEnd) break;
      if (lexer.matchesKeyword('trailer')) {
        lexer.pos += 7;
        lexer.skipWhitespace();
        final value = lexer.parseValue();
        if (value is Map) trailer = value.cast<String, Object?>();
        break;
      }
      final start = lexer.readInt();
      final count = lexer.readInt();
      for (var i = 0; i < count; i++) {
        lexer.skipWhitespace();
        final offset = lexer.readInt();
        final generation = lexer.readInt();
        lexer.skipWhitespace();
        final flag = lexer.parseKeyword();
        if (flag == 'n') {
          entries[start + i] = _XrefEntry.uncompressed(offset, generation);
        } else {
          entries[start + i] = _XrefEntry.free();
        }
      }
    }
    return _XrefSection(entries, trailer);
  }

  _XrefSection _parseXrefStream(PdfLexer lexer) {
    final indirect = lexer.parseIndirectObject(resolveLength: (_) => null);
    final value = indirect.value;
    if (value is! PdfStream) {
      throw const PdfFormatException('Expected xref stream');
    }
    final dict = value.dict;
    final decoded = decodeStreamData(value, (v) => v).data;
    final w = _intList(dict['W']);
    if (w.length < 3) {
      throw const PdfFormatException('Invalid xref stream /W');
    }
    final size = dict['Size'] is int ? dict['Size'] as int : 0;
    final index = _intList(dict['Index']);
    final ranges = index.isEmpty ? [0, size] : index;
    final entries = <int, _XrefEntry>{};
    final w1 = w[0];
    final w2 = w[1];
    final w3 = w[2];
    final entrySize = w1 + w2 + w3;
    if (entrySize <= 0) {
      throw const PdfFormatException('Invalid xref stream entry size');
    }
    var pos = 0;
    for (var r = 0; r + 1 < ranges.length; r += 2) {
      final start = ranges[r];
      final count = ranges[r + 1];
      for (var i = 0; i < count; i++) {
        if (pos + entrySize > decoded.length) break;
        final type = w1 == 0 ? 1 : _readBigEndian(decoded, pos, w1);
        final field2 = _readBigEndian(decoded, pos + w1, w2);
        final field3 = _readBigEndian(decoded, pos + w1 + w2, w3);
        pos += entrySize;
        final num = start + i;
        switch (type) {
          case 0:
            entries[num] = _XrefEntry.free();
            break;
          case 1:
            entries[num] = _XrefEntry.uncompressed(field2, field3);
            break;
          case 2:
            entries[num] = _XrefEntry.compressed(field2, field3);
            break;
          default:
            break;
        }
      }
    }
    return _XrefSection(entries, dict);
  }

  static int _readBigEndian(Uint8List data, int offset, int width) {
    var value = 0;
    for (var i = 0; i < width; i++) {
      value = (value << 8) | data[offset + i];
    }
    return value;
  }

  List<int> _intList(Object? value) {
    if (value is List) {
      final result = <int>[];
      for (final item in value) {
        if (item is int) {
          result.add(item);
        } else if (item is num) {
          result.add(item.toInt());
        }
      }
      return result;
    }
    return const [];
  }

  void _scanForObjects() {
    final entries = <int, _XrefEntry>{};
    final len = bytes.length;
    for (var i = 0; i + 2 < len; i++) {
      if (bytes[i] != 0x6F || bytes[i + 1] != 0x62 || bytes[i + 2] != 0x6A) {
        continue;
      }
      if (i > 0 && !PdfLexer.isWhitespace(bytes[i - 1])) continue;
      if (i + 3 < len && !PdfLexer.isDelimiter(bytes[i + 3])) continue;
      var p = i - 1;
      while (p >= 0 && PdfLexer.isWhitespace(bytes[p])) {
        p--;
      }
      final genEnd = p + 1;
      while (p >= 0 && bytes[p] >= 0x30 && bytes[p] <= 0x39) {
        p--;
      }
      final genStart = p + 1;
      if (genStart == genEnd) continue;
      while (p >= 0 && PdfLexer.isWhitespace(bytes[p])) {
        p--;
      }
      final numEnd = p + 1;
      while (p >= 0 && bytes[p] >= 0x30 && bytes[p] <= 0x39) {
        p--;
      }
      final numStart = p + 1;
      if (numStart == numEnd) continue;
      final num = int.tryParse(String.fromCharCodes(bytes, numStart, numEnd));
      final gen = int.tryParse(String.fromCharCodes(bytes, genStart, genEnd));
      if (num == null || gen == null) continue;
      entries.putIfAbsent(num, () => _XrefEntry.uncompressed(numStart, gen));
    }
    _xref.addAll(entries);

    final trailerPos = _lastIndexOfAscii('trailer', len - 1);
    if (trailerPos >= 0) {
      try {
        final lexer = PdfLexer(bytes, pos: trailerPos + 7);
        lexer.skipWhitespace();
        final value = lexer.parseValue();
        if (value is Map) _trailer = value.cast<String, Object?>();
      } catch (_) {
        // Ignore malformed trailer.
      }
    }
    var rootIsCatalog = false;
    if (_trailer != null && _trailer!['Root'] != null) {
      final root = resolve(_trailer!['Root']);
      rootIsCatalog =
          root is Map && (root['Type'] == 'Catalog' || root['Pages'] != null);
    }
    if (!rootIsCatalog) {
      for (final entry in _xref.entries) {
        if (entry.value.type != _XrefType.uncompressed) continue;
        try {
          final obj = getObject(entry.key);
          if (obj is Map &&
              (obj['Type'] == 'Catalog' || obj['Pages'] != null)) {
            _trailer ??= <String, Object?>{};
            _trailer!['Root'] = PdfRef(entry.key, entry.value.generation);
            break;
          }
        } catch (_) {
          // Ignore unparseable objects during fallback scanning.
        }
      }
    }
  }

  /// Resolves indirect references (repeatedly, with a cycle guard).
  Object? resolve(Object? value) {
    var current = value;
    var guard = 0;
    while (current is PdfRef && guard++ < 32) {
      current = getObject(current.number);
    }
    return current;
  }

  /// Loads an object by object number.
  Object? getObject(int number) {
    if (_objectCache.containsKey(number)) return _objectCache[number];
    final entry = _xref[number];
    if (entry == null) return null;
    if (entry.type == _XrefType.free) {
      _objectCache[number] = null;
      return null;
    }
    if (_loading.contains(number)) return null;
    _loading.add(number);
    try {
      Object? value;
      if (entry.type == _XrefType.uncompressed) {
        final lexer = PdfLexer(bytes, pos: entry.offset);
        final indirect = lexer.parseIndirectObject(
          resolveLength: (ref) {
            final resolved = resolve(ref);
            return resolved is int ? resolved : null;
          },
        );
        value = indirect.value;
      } else {
        final objStm = _getObjStm(entry.objStmNumber);
        value = objStm?.getObject(entry.index, this);
      }
      _objectCache[number] = value;
      return value;
    } finally {
      _loading.remove(number);
    }
  }

  _ObjStm? _getObjStm(int number) {
    if (_objStmCache.containsKey(number)) return _objStmCache[number];
    final obj = getObject(number);
    if (obj is! PdfStream) return null;
    final decoded = decodeStream(obj).data;
    final n = obj.dict['N'] is int ? obj.dict['N'] as int : 0;
    final first = obj.dict['First'] is int ? obj.dict['First'] as int : 0;
    final lexer = PdfLexer(decoded, pos: 0);
    final objectNumbers = <int>[];
    final offsets = <int, int>{};
    for (var i = 0; i < n; i++) {
      try {
        final objNum = lexer.readInt();
        final offset = lexer.readInt();
        objectNumbers.add(objNum);
        offsets[objNum] = first + offset;
      } catch (_) {
        break;
      }
    }
    final stm = _ObjStm(decoded, objectNumbers, offsets);
    _objStmCache[number] = stm;
    return stm;
  }

  /// Decodes a stream's filter chain, caching the result on the stream.
  DecodedStream decodeStream(
    PdfStream stream, {
    bool stopAtImageCodec = false,
  }) {
    if (stopAtImageCodec) {
      if (stream.decoded != null && stream.remainingFilters != null) {
        return DecodedStream(stream.decoded!, stream.remainingFilters!);
      }
      final decoded = decodeStreamData(stream, resolve, stopAtImageCodec: true);
      stream.decoded = decoded.data;
      stream.remainingFilters = decoded.remainingFilters;
      return decoded;
    }
    if (stream.decoded != null && stream.remainingFilters == null) {
      return DecodedStream(stream.decoded!, const []);
    }
    final decoded = decodeStreamData(stream, resolve);
    stream.decoded = decoded.data;
    stream.remainingFilters = null;
    return decoded;
  }

  /// The document catalog.
  PdfDict get catalog {
    if (_catalog != null) return _catalog!;
    final root = resolve(_trailer?['Root']);
    if (root is Map) {
      _catalog = root.cast<String, Object?>();
      return _catalog!;
    }
    throw const PdfFormatException('PDF catalog not found');
  }

  /// All pages in document order.
  List<PdfPageInfo> get pages {
    if (_pages != null) return _pages!;
    final result = <PdfPageInfo>[];
    final visited = HashSet<Object>.identity();
    final rootPages = resolve(catalog['Pages']);
    if (rootPages is Map) {
      _collectPages(
        rootPages.cast<String, Object?>(),
        const _Inherited(),
        result,
        visited,
      );
    }
    if (result.isEmpty) {
      _collectPagesByScan(result);
    }
    if (result.isEmpty) {
      throw const PdfFormatException('PDF page tree not found');
    }
    _pages = result;
    return result;
  }

  _Inherited _mergeInherited(PdfDict node, _Inherited inherited) {
    final mediaBox =
        _toDoubleList(resolve(node['MediaBox'])) ?? inherited.mediaBox;
    final cropBox =
        _toDoubleList(resolve(node['CropBox'])) ?? inherited.cropBox;
    final resourcesVal = resolve(node['Resources']);
    final resources = resourcesVal is Map
        ? resourcesVal.cast<String, Object?>()
        : inherited.resources;
    final rotateVal = resolve(node['Rotate']);
    final rotation = rotateVal is num ? rotateVal.toInt() : inherited.rotation;
    final userUnitVal = resolve(node['UserUnit']);
    final userUnit = userUnitVal is num
        ? userUnitVal.toDouble()
        : inherited.userUnit;
    return _Inherited(
      mediaBox: mediaBox,
      cropBox: cropBox,
      resources: resources,
      rotation: rotation,
      userUnit: userUnit,
    );
  }

  void _collectPages(
    PdfDict node,
    _Inherited inherited,
    List<PdfPageInfo> result,
    HashSet<Object> visited,
  ) {
    if (!visited.add(node)) return;
    final merged = _mergeInherited(node, inherited);
    final kids = resolve(node['Kids']);
    final type = node['Type'];
    if (kids is List && (type == 'Pages' || kids.isNotEmpty)) {
      for (final kid in kids) {
        final kidDict = resolve(kid);
        if (kidDict is Map) {
          _collectPages(
            kidDict.cast<String, Object?>(),
            merged,
            result,
            visited,
          );
        }
      }
      return;
    }
    result.add(_makePageInfo(node, merged, result.length));
  }

  PdfPageInfo _makePageInfo(PdfDict node, _Inherited inherited, int index) {
    final merged = _mergeInherited(node, inherited);
    final mb = merged.mediaBox ?? const [0.0, 0.0, 612.0, 792.0];
    final cb = merged.cropBox ?? mb;
    final rot = _normalizeRotation(merged.rotation ?? 0);
    final uu = merged.userUnit ?? 1.0;
    return PdfPageInfo(
      index: index,
      dict: node,
      resources: merged.resources ?? const {},
      mediaBox: mb,
      cropBox: cb,
      rotation: rot,
      userUnit: uu,
      contents: _collectContents(node['Contents']),
    );
  }

  void _collectPagesByScan(List<PdfPageInfo> result) {
    final keys = _xref.keys.toList()..sort();
    for (final num in keys) {
      final entry = _xref[num];
      if (entry == null || entry.type == _XrefType.free) continue;
      Object? obj;
      try {
        obj = getObject(num);
      } catch (_) {
        continue;
      }
      if (obj is! Map) continue;
      final dict = obj.cast<String, Object?>();
      final type = dict['Type'];
      if (type == 'Page' ||
          (type == null &&
              dict.containsKey('Contents') &&
              !dict.containsKey('Kids'))) {
        final inherited = _inheritedFromAncestors(dict);
        result.add(_makePageInfo(dict, inherited, result.length));
      }
    }
  }

  _Inherited _inheritedFromAncestors(PdfDict node) {
    final ancestors = <PdfDict>[];
    final visited = HashSet<Object>.identity();
    var parent = resolve(node['Parent']);
    while (parent is Map && visited.add(parent)) {
      final dict = parent.cast<String, Object?>();
      ancestors.add(dict);
      parent = resolve(dict['Parent']);
    }
    var inherited = const _Inherited();
    for (final ancestor in ancestors.reversed) {
      inherited = _mergeInherited(ancestor, inherited);
    }
    return inherited;
  }

  List<PdfStream> _collectContents(Object? value) {
    final resolved = resolve(value);
    final result = <PdfStream>[];
    if (resolved is PdfStream) {
      result.add(resolved);
    } else if (resolved is List) {
      for (final item in resolved) {
        final r = resolve(item);
        if (r is PdfStream) {
          result.add(r);
        } else if (r is List) {
          for (final nested in r) {
            final n = resolve(nested);
            if (n is PdfStream) result.add(n);
          }
        }
      }
    }
    return result;
  }

  List<double>? _toDoubleList(Object? value) {
    if (value is List && value.length >= 4) {
      final result = <double>[];
      for (var i = 0; i < 4; i++) {
        final v = resolve(value[i]);
        if (v is num) {
          result.add(v.toDouble());
        } else {
          return null;
        }
      }
      return result;
    }
    return null;
  }

  static int _normalizeRotation(int rotation) {
    final r = ((rotation % 360) + 360) % 360;
    return ((r / 90).round() * 90) % 360;
  }

  /// Returns a parsed font for [fontDict], cached by dictionary identity.
  PdfFont getFont(PdfDict fontDict, String resourceName) {
    final cached = _fontCache[fontDict];
    if (cached != null) return cached;
    final font = PdfFont.parse(this, fontDict, resourceName);
    _fontCache[fontDict] = font;
    return font;
  }

  /// Returns a parsed color space for [value], cached by identity.
  PdfColorSpace getColorSpace(Object? value) {
    final resolved = resolve(value);
    if (resolved is PdfColorSpace) return resolved;
    final cached = _colorSpaceCache[resolved];
    if (cached != null) return cached;
    final cs = PdfColorSpace.parse(this, resolved);
    _colorSpaceCache[resolved] = cs;
    return cs;
  }
}
