import 'package:converter/src/conversion_spec.dart';

class ConversionSpecs {
  ConversionSpecs._();

  static ConversionSpec map(ConversionSpec valueSpec, {ConversionSpec? keySpec}) => ConversionSpec.toMap<Map, dynamic, dynamic>(
    representAsMap: (v) => v,
    creator: (map) => {...map},
    keySpec: keySpec ?? ConversionSpec.toValue(),
    valueSpec: valueSpec,
  );

  static ConversionSpec list(ConversionSpec elementSpec) =>
      ConversionSpec.toList<Iterable>(representAsList: (v) => v, creator: (items) => [...items], elementSpec: elementSpec);
}
