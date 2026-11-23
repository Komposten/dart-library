import 'package:converter/src/conversion_spec.dart';

class ConversionSpecs {
  ConversionSpecs._();

  static ConversionSpec map(ConversionSpec valueSpec, {ConversionSpec? keySpec, bool cache = true}) => ConversionSpec.toMap<Map, dynamic, dynamic>(
    representAsMap: (v) => v,
    creator: (map) => {...map},
    keySpec: keySpec ?? ConversionSpec.toValue(cache: cache),
    valueSpec: valueSpec,
    cache: cache
  );

  static ConversionSpec list(ConversionSpec elementSpec, {bool cache = true}) => ConversionSpec.toList<Iterable>(
    representAsList: (v) => v,
    creator: (items) => [...items],
    elementSpec: elementSpec
  );
}
