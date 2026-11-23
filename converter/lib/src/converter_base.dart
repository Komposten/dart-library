import 'package:converter/src/conversion_spec.dart';
import 'package:converter/src/conversion_specs.dart';

final class Converter {
  /// Converts [json] into an object of type [T] using the provided [ConversionSpec]
  ///
  /// To convert [json] into a [List], use [ConversionSpecs.list] as [spec].
  /// To convert [json] into a [Map], use [ConversionSpecs.map] as [spec].
  static dynamic read<T>(Object json, ConversionSpec spec) {
    switch (spec) {
      case ToObjectConversionSpec():
        if (json is! Map) {
          throw ArgumentError(
            '${_typeName(ToObjectConversionSpec)} can only be applied to maps, not ${_typeName(json.runtimeType)}',
          );
        }
        final parametersPositional = <dynamic>[];
        final parametersNamed = <Symbol, dynamic>{};
        json.forEach((key, value) {
          final field = spec.field(key);
          if (field != null) {
            value = read(value, field.spec);

            if (field.positional) {
              parametersPositional.add(value);
            } else {
              parametersNamed[field.symbol] = value;
            }
          }
        });

        return Function.apply(spec.creator, parametersPositional, parametersNamed);
      case ToMapConversionSpec():
        if (json is! Map) {
          throw ArgumentError(
            '${_typeName(ToMapConversionSpec)} can only be applied to maps, not ${_typeName(json.runtimeType)}',
          );
        }
        final entries = json.map((key, value) => MapEntry(read(key, spec.keySpec), read(value, spec.valueSpec)));
        return Function.apply(spec.creator, [entries]);
      case ToListConversionSpec():
        if (json is! Iterable) {
          throw ArgumentError(
            '${_typeName(ToListConversionSpec)} can only be applied to iterables, not ${_typeName(json.runtimeType)}',
          );
        }
        final values = json.map((element) => read(element, spec.elementSpec));
        return Function.apply(spec.creator, [values]);
      case ToValueConversionSpec():
        return json;
    }
  }

  /// Converts [object] into a json structure using the provided [ConversionSpec].
  ///
  /// To convert a [List], use [ConversionSpecs.list] as [spec].
  /// To convert a [Map], use [ConversionSpecs.map] as [spec].
  static dynamic write(dynamic object, ConversionSpec spec) {
    switch (spec) {
      case ToObjectConversionSpec():
        return Map.fromEntries(spec.fields.map((field) => MapEntry(field.name, write(field.getter(object), field.spec))));
      case ToMapConversionSpec():
        return spec.represent(object).map((key, value) => MapEntry(write(key, spec.keySpec), write(value, spec.valueSpec)));
      case ToListConversionSpec():
        return spec.represent(object).map((element) => write(element, spec.elementSpec));
      case ToValueConversionSpec():
        return object;
    }
  }
}

/// Strips generics and leading underscores so that names like `_Map<String, Object>` read as `Map`
/// in error messages.
String _typeName(Type type) {
  final typeName = type.toString();
  final genericsIndex = typeName.indexOf('<');
  final nameWithoutGenerics = genericsIndex == -1 ? typeName : typeName.substring(0, genericsIndex);
  return nameWithoutGenerics.startsWith('_') ? nameWithoutGenerics.substring(1) : nameWithoutGenerics;
}
