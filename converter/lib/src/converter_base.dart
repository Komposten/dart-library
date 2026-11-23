import 'package:converter/src/conversion_spec.dart';
import 'package:converter/src/conversion_specs.dart';

final class Converter {
  static bool enableDebugLogging = false;

  static final _specCache = <Type, ConversionSpec>{};

  static final _defaultGlobalSpecs = {
    num: (canMap: (v) => v is num, spec: ConversionSpec.toValue()),
    bool: (canMap: (v) => v is bool, spec: ConversionSpec.toValue()),
    String: (canMap: (v) => v is String, spec: ConversionSpec.toValue()),
    null: (canMap: (v) => v == null, spec: ConversionSpec.toValue()),

    // elementSpec and valueSpec here don't matter since the "global specs" are only used for _writing_, never reading
    Iterable: (canMap: (v) => v is Iterable, spec: ConversionSpecs.list(ConversionSpec.toValue())),
    Map: (canMap: (v) => v is Map, spec: ConversionSpecs.map(ConversionSpec.toValue())),
  };

  static final _globalSpecs = {..._defaultGlobalSpecs};

  static void registerGlobalSpec<T>(ConversionSpec spec) {
    _globalSpecs[T] = (canMap: (v) => v is T, spec: spec);
    _specCache.remove(T);
  }

  static void unregisterGlobalSpec<T>() {
    final defaultSpec = _defaultGlobalSpecs[T];

    if (defaultSpec != null) {
      _globalSpecs[T] = defaultSpec;
    } else {
      _globalSpecs.remove(T);
    }
    _specCache.remove(T);
  }

  /// Converts [json] into an object of type [T] using the provided [ConversionSpec]
  ///
  /// To convert [json] into a [List] use [ConversionSpecs.list] as [spec].
  /// To convert [json] into a [Map] use [ConversionSpecs.map] as [spec].
  static dynamic read<T>(Object json, ConversionSpec spec) {
    switch (spec) {
      case ToObjectConversionSpec():
        if (json is! Map) {
          throw ArgumentError('$ToObjectConversionSpec can only be applied to maps, not ${json.runtimeType}');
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
          throw ArgumentError('$ToMapConversionSpec can only be applied to maps, not ${json.runtimeType}');
        }
        final entries = json.map((key, value) => MapEntry(read(key, spec.keySpec), read(value, spec.valueSpec)));
        return Function.apply(spec.creator, [entries]);
      case ToListConversionSpec():
        if (json is! Iterable) {
          throw ArgumentError('$ToListConversionSpec can only be applied to iterables, not ${json.runtimeType}');
        }
        final values = json.map((element) => read(element, spec.elementSpec));
        return Function.apply(spec.creator, [values]);
      case ToValueConversionSpec():
        return json;
    }
  }

  /// Converts [object] into a json structure
  ///
  /// [object] will be converted using a [ConversionSpec].
  /// First, [object.spec] is tried.
  /// If no such method exists or it returns null, the [Converter]s global list of specs is checked.
  ///
  /// An [ArgumentError] is thrown if no spec can be found for the type.
  static dynamic write(dynamic object) {
    final spec = _getSpec(object);
    switch (spec) {
      case ToObjectConversionSpec():
        return Map.fromEntries(spec.fields.map((field) => MapEntry(field.name, write(field.getter(object)))));
      case ToMapConversionSpec():
        return spec.representAsMap(object).map((key, value) => MapEntry(write(key), write(value)));
      case ToListConversionSpec():
        return spec.representAsList(object).map(write);
      case ToValueConversionSpec():
        return object;
    }
  }

  static ConversionSpec _getSpec(dynamic object) {
    var spec = _specCache[object.runtimeType];

    if (spec == null) {
      try {
        spec = object.spec;
      } catch (e) {
        // no spec found; silently ignore since there may be a global spec for the type
        if (enableDebugLogging) {
          print('Failed to call `spec` on $object: $e');
        }
      }
    }

    if (spec == null) {
      for (final mapper in _globalSpecs.values) {
        if (mapper.canMap(object)) {
          spec = mapper.spec;
        }
      }
    }

    if (spec == null) {
      throw ArgumentError('Type ${object.runtimeType} has neither a spec field/getter nor a globally registered spec');
    }

    if (spec.cache) {
      _specCache[object.runtimeType] = spec;
    }

    return spec;
  }
}
