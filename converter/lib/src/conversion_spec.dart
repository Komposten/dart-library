import 'package:converter/src/field.dart';

sealed class ConversionSpec {
  const ConversionSpec();

  factory ConversionSpec.toObject({required List<Field> fields, required Function creator}) =>
      ToObjectConversionSpec(fields: fields, creator: creator);

  static ConversionSpec toMap<T, K, V>({
    required Map<K, V> Function(T) representAsMap,
    required T Function(Map) creator,
    required ConversionSpec keySpec,
    required ConversionSpec valueSpec,
  }) => ToMapConversionSpec(representAsMap: representAsMap, creator: creator, keySpec: keySpec, valueSpec: valueSpec);

  static ConversionSpec toList<E>({
    required Iterable Function(E) representAsList,
    required E Function(Iterable) creator,
    required ConversionSpec elementSpec,
    bool cache = true,
  }) => ToListConversionSpec(representAsList: representAsList, creator: creator, elementSpec: elementSpec);

  factory ConversionSpec.toValue() => ToValueConversionSpec();
}

class ToObjectConversionSpec extends ConversionSpec {
  final List<Field> fields;
  final Function creator;

  ToObjectConversionSpec({required this.fields, required this.creator});

  Field? field(String name) => fields.where((e) => e.name == name).firstOrNull;
}

class ToMapConversionSpec<T, K, V> extends ConversionSpec {
  final Map<K, V> Function(T) _representAsMap;
  final T Function(Map) creator;
  final ConversionSpec keySpec;
  final ConversionSpec valueSpec;

  const ToMapConversionSpec({
    required this._representAsMap,
    required this.creator,
    required this.keySpec,
    required this.valueSpec,
  });

  Map<K, V> represent(dynamic object) => _representAsMap(object as T);
}

class ToListConversionSpec<E> extends ConversionSpec {
  final Iterable Function(E) _representAsList;
  final E Function(Iterable) creator;
  final ConversionSpec elementSpec;

  const ToListConversionSpec({required this._representAsList, required this.creator, required this.elementSpec});

  Iterable represent(dynamic object) => _representAsList(object as E);
}

class ToValueConversionSpec extends ConversionSpec {
  const ToValueConversionSpec();
}
