import 'package:converter/src/field.dart';

sealed class ConversionSpec {
  final bool cache;

  const ConversionSpec({this.cache = true});

  factory ConversionSpec.toObject({required List<Field> fields, required Function creator, bool cache = true}) =>
      ToObjectConversionSpec(fields: fields, creator: creator, cache: cache);

  static ConversionSpec toMap<T, K, V>({
    required Map<K, V> Function(T) representAsMap,
    required T Function(Map) creator,
    required ConversionSpec keySpec,
    required ConversionSpec valueSpec,
    bool cache = true,
  }) =>
      ToMapConversionSpec(representAsMap: representAsMap, creator: creator, keySpec: keySpec, valueSpec: valueSpec, cache: cache);

  static ConversionSpec toList<E>({
    required Iterable Function(E) representAsList,
    required E Function(Iterable) creator,
    required ConversionSpec elementSpec,
    bool cache = true,
  }) => ToListConversionSpec(representAsList: representAsList, creator: creator, elementSpec: elementSpec, cache: cache);

  factory ConversionSpec.toValue({bool cache = true}) => ToValueConversionSpec(cache: cache);
}

class ToObjectConversionSpec extends ConversionSpec {
  final List<Field> fields;
  final Function creator;

  ToObjectConversionSpec({required this.fields, required this.creator, super.cache});

  Field? field(String name) => fields.where((e) => e.name == name).firstOrNull;
}

class ToMapConversionSpec<T, K, V> extends ConversionSpec {
  final Map<K, V> Function(T) representAsMap;
  final T Function(Map) creator;
  final ConversionSpec keySpec;
  final ConversionSpec valueSpec;

  const ToMapConversionSpec({
    required this.representAsMap,
    required this.creator,
    required this.keySpec,
    required this.valueSpec,
    super.cache,
  });
}

class ToListConversionSpec<E> extends ConversionSpec {
  final Iterable Function(E) representAsList;
  final E Function(Iterable) creator;
  final ConversionSpec elementSpec;

  const ToListConversionSpec({required this.representAsList, required this.creator, required this.elementSpec, super.cache});
}

class ToValueConversionSpec extends ConversionSpec {
  const ToValueConversionSpec({super.cache});
}
