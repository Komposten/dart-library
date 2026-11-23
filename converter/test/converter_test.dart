import 'package:converter/converter.dart';
import 'package:test/test.dart';

void main() {
  Converter.enableDebugLogging = true;

  // TODO Add tests for:
  //      - Deserializing class with no spec getter and no global spec
  //      - Registering a global spec for a class without a spec getter
  //      - Registering a global spec for a class with a spec getter (should still use the getter)
  //      - Reading and writing all types (object, map, list, primitive)
  group('Converter', () {
    group('read', () {
      test('singleObject', () {
        final json = {
          'id': 0,
          'name': 'Bob',
          'nested': {'group': 'cats'},
        };
        final actual = Converter.read<TestObject>(json, TestObject.typeSpec);

        expect(actual, isNotNull);
        expect(actual.id, equals(0));
        expect(actual.name, equals('Bob'));
        expect(actual.nested, isNotNull);
        expect(actual.nested.group, equals('cats'));
      });

      test('list', () {
        final json = [
          {
            'id': 0,
            'name': 'Bob',
            'nested': {'group': 'cats'},
          },
          {
            'id': 1,
            'name': 'Kate',
            'nested': {'group': 'cats'},
          },
        ];
        final actual = Converter.read<List<TestObject>>(json, ConversionSpecs.list(TestObject.typeSpec));

        expect(actual, isList);
        expect(actual, hasLength(2));
        expect(actual[0].id, equals(0));
        expect(actual[0].name, equals('Bob'));
        expect(actual[0].nested, isNotNull);
        expect(actual[0].nested.group, equals('cats'));
        expect(actual[1].id, equals(1));
        expect(actual[1].name, equals('Kate'));
        expect(actual[1].nested, isNotNull);
        expect(actual[1].nested.group, equals('cats'));
      });
    });
  });

  group('write', () {
    test('singleObject', () {
      final object = TestObject(
        id: 0,
        name: 'Bob',
        nested: TestObject2(group: 'cats'),
      );

      final actual = Converter.write(object);

      expect(
        actual,
        equals({
          'id': 0,
          'name': 'Bob',
          'nested': {'group': 'cats'},
        }),
      );
    });

    test('list', () {
      final objects = [
        TestObject(
          id: 0,
          name: 'Bob',
          nested: TestObject2(group: 'cats'),
        ),
        TestObject(
          id: 1,
          name: 'Kate',
          nested: TestObject2(group: 'cats'),
        ),
      ];

      final actual = Converter.write(objects);

      expect(
        actual,
        equals([
          {
            'id': 0,
            'name': 'Bob',
            'nested': {'group': 'cats'},
          },
          {
            'id': 1,
            'name': 'Kate',
            'nested': {'group': 'cats'},
          },
        ]),
      );
    });

    test('map', () {
      final objects = {
        'bob': TestObject(
          id: 0,
          name: 'Bob',
          nested: TestObject2(group: 'cats'),
        ),
        'kate': TestObject(
          id: 1,
          name: 'Kate',
          nested: TestObject2(group: 'cats'),
        ),
      };

      final actual = Converter.write(objects);

      expect(
        actual,
        equals({
          'bob': {
            'id': 0,
            'name': 'Bob',
            'nested': {'group': 'cats'},
          },
          'kate': {
            'id': 1,
            'name': 'Kate',
            'nested': {'group': 'cats'},
          },
        }),
      );
    });
  });
}

class TestObject {
  static final ConversionSpec typeSpec = ConversionSpec.toObject(
    fields: [
      Field.named('id', int, (o) => o.id),
      Field.named('name', String, (o) => o.name),
      Field.named('nested', TestObject2, (o) => o.nested, spec: TestObject2.typeSpec),
    ],
    creator: TestObject.new,
  );

  final int id;
  final String name;
  final TestObject2 nested;

  TestObject({required this.id, required this.name, required this.nested});

  ConversionSpec get spec => typeSpec;
}

class TestObject2 {
  static final ConversionSpec typeSpec = ConversionSpec.toObject(
    fields: [Field.named('group', String, (o) => o.group)],
    creator: TestObject2.new,
  );

  final String group;

  TestObject2({required this.group});

  ConversionSpec get spec => typeSpec;
}
