import 'dart:typed_data';

import 'package:pdf_parser/src/document.dart';
import 'package:pdf_parser/src/objects.dart';

/// The kind of a PDF color space.
enum PdfColorSpaceType {
  deviceGray,
  deviceRGB,
  deviceCMYK,
  indexed,
  iccBased,
  separation,
  deviceN,
  calGray,
  calRGB,
  lab,
  pattern,
  unknown,
}

/// A PDF color space, including the number of components used by image data.
class PdfColorSpace {
  /// A descriptive name such as `DeviceRGB`, `Indexed`, or `ICCBased`.
  final String name;

  /// Number of components in the image data for this color space.
  ///
  /// For `Indexed` this is 1 (the palette index). For `Separation` and
  /// `DeviceN` it is the number of colorants. For `ICCBased` it is the `/N`
  /// value of the ICC profile stream.
  final int components;

  final PdfColorSpaceType type;

  /// Base/alternate color space for `Indexed`, `Separation`, and `DeviceN`.
  final PdfColorSpace? base;

  /// Highest palette index for `Indexed` color spaces.
  final int? hival;

  /// Palette lookup table for `Indexed` color spaces.
  final Uint8List? lookup;

  /// Colorant names for `Separation` and `DeviceN`.
  final List<String>? colorantNames;

  const PdfColorSpace({
    required this.name,
    required this.components,
    required this.type,
    this.base,
    this.hival,
    this.lookup,
    this.colorantNames,
  });

  static const PdfColorSpace deviceGray = PdfColorSpace(
    name: 'DeviceGray',
    components: 1,
    type: PdfColorSpaceType.deviceGray,
  );

  static const PdfColorSpace deviceRGB = PdfColorSpace(
    name: 'DeviceRGB',
    components: 3,
    type: PdfColorSpaceType.deviceRGB,
  );

  static const PdfColorSpace deviceCMYK = PdfColorSpace(
    name: 'DeviceCMYK',
    components: 4,
    type: PdfColorSpaceType.deviceCMYK,
  );

  static const PdfColorSpace unknown = PdfColorSpace(
    name: 'Unknown',
    components: 1,
    type: PdfColorSpaceType.unknown,
  );

  bool get isGray =>
      type == PdfColorSpaceType.deviceGray ||
      type == PdfColorSpaceType.calGray ||
      (type == PdfColorSpaceType.iccBased && components == 1);

  bool get isRgb =>
      type == PdfColorSpaceType.deviceRGB ||
      type == PdfColorSpaceType.calRGB ||
      (type == PdfColorSpaceType.iccBased && components == 3);

  bool get isCmyk =>
      type == PdfColorSpaceType.deviceCMYK ||
      (type == PdfColorSpaceType.iccBased && components == 4);

  /// Parses a color space from a PDF value (name or array).
  static PdfColorSpace parse(PdfDocument doc, Object? value) {
    final resolved = doc.resolve(value);
    if (resolved is String) {
      return _fromName(resolved);
    }
    if (resolved is List && resolved.isNotEmpty) {
      final first = doc.resolve(resolved[0]);
      if (first is String) {
        return _fromArray(doc, first, resolved);
      }
    }
    return unknown;
  }

  static PdfColorSpace _fromName(String name) {
    switch (name) {
      case 'DeviceGray':
      case 'G':
        return deviceGray;
      case 'DeviceRGB':
      case 'RGB':
        return deviceRGB;
      case 'DeviceCMYK':
      case 'CMYK':
        return deviceCMYK;
      case 'Pattern':
        return const PdfColorSpace(
          name: 'Pattern',
          components: 0,
          type: PdfColorSpaceType.pattern,
        );
      default:
        return PdfColorSpace(
          name: name,
          components: 1,
          type: PdfColorSpaceType.unknown,
        );
    }
  }

  static PdfColorSpace _fromArray(
    PdfDocument doc,
    String kind,
    List<Object?> array,
  ) {
    switch (kind) {
      case 'Indexed':
      case 'I':
        if (array.length >= 4) {
          final base = parse(doc, array[1]);
          final hival = doc.resolve(array[2]);
          final lookupVal = doc.resolve(array[3]);
          Uint8List? lookup;
          if (lookupVal is PdfString) {
            lookup = lookupVal.bytes;
          } else if (lookupVal is PdfStream) {
            lookup = doc.decodeStream(lookupVal).data;
          }
          return PdfColorSpace(
            name: 'Indexed',
            components: 1,
            type: PdfColorSpaceType.indexed,
            base: base,
            hival: hival is num ? hival.toInt() : null,
            lookup: lookup,
          );
        }
        break;
      case 'ICCBased':
        if (array.length >= 2) {
          final streamVal = doc.resolve(array[1]);
          var n = 3;
          if (streamVal is PdfStream) {
            final nVal = doc.resolve(streamVal.dict['N']);
            if (nVal is num) n = nVal.toInt();
          }
          return PdfColorSpace(
            name: 'ICCBased',
            components: n,
            type: PdfColorSpaceType.iccBased,
            base: n == 1
                ? deviceGray
                : n == 4
                ? deviceCMYK
                : deviceRGB,
          );
        }
        break;
      case 'Separation':
        if (array.length >= 3) {
          final colorant = doc.resolve(array[1]);
          final alternate = parse(doc, array[2]);
          return PdfColorSpace(
            name: 'Separation',
            components: 1,
            type: PdfColorSpaceType.separation,
            base: alternate,
            colorantNames: colorant is String ? [colorant] : null,
          );
        }
        break;
      case 'DeviceN':
        if (array.length >= 3) {
          final namesVal = doc.resolve(array[1]);
          final alternate = parse(doc, array[2]);
          final names = <String>[];
          if (namesVal is List) {
            for (final item in namesVal) {
              final r = doc.resolve(item);
              if (r is String) names.add(r);
            }
          }
          return PdfColorSpace(
            name: 'DeviceN',
            components: names.isEmpty ? 1 : names.length,
            type: PdfColorSpaceType.deviceN,
            base: alternate,
            colorantNames: names.isEmpty ? null : names,
          );
        }
        break;
      case 'CalGray':
        return const PdfColorSpace(
          name: 'CalGray',
          components: 1,
          type: PdfColorSpaceType.calGray,
        );
      case 'CalRGB':
        return const PdfColorSpace(
          name: 'CalRGB',
          components: 3,
          type: PdfColorSpaceType.calRGB,
        );
      case 'Lab':
        return const PdfColorSpace(
          name: 'Lab',
          components: 3,
          type: PdfColorSpaceType.lab,
        );
      case 'Pattern':
        return const PdfColorSpace(
          name: 'Pattern',
          components: 0,
          type: PdfColorSpaceType.pattern,
        );
      case 'DeviceGray':
        return deviceGray;
      case 'DeviceRGB':
        return deviceRGB;
      case 'DeviceCMYK':
        return deviceCMYK;
      default:
        break;
    }
    return PdfColorSpace(
      name: kind,
      components: 1,
      type: PdfColorSpaceType.unknown,
    );
  }

  @override
  String toString() => 'PdfColorSpace($name, components: $components)';
}
