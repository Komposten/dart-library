import 'package:converter/converter.dart';
import 'package:test/test.dart';

Matcher throwsArgumentErrorWithMessage(String message) =>
    throwsA(isA<ArgumentError>().having((e) => e.message, 'message', equals(message)));

void main() {
  group('Converter', () {
    group('read', () {
      test('singleObject', () {
        final json = {
          'id': 0,
          'name': 'Bob',
          'nested': {'group': 'cats'},
        };
        final actual = Converter.read<TestObject>(json, TestObject.spec);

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
        final actual = Converter.read<List<TestObject>>(json, ConversionSpecs.list(TestObject.spec));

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

      test('map', () {
        final json = {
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
        };
        final actual = Converter.read<Map>(json, ConversionSpecs.map(TestObject.spec));

        expect(actual, isMap);
        expect(actual, hasLength(2));
        expect(actual['bob'], isA<TestObject>());
        expect(actual['bob'].id, equals(0));
        expect(actual['bob'].name, equals('Bob'));
        expect(actual['bob'].nested, isNotNull);
        expect(actual['bob'].nested.group, equals('cats'));
        expect(actual['kate'], isA<TestObject>());
        expect(actual['kate'].id, equals(1));
        expect(actual['kate'].name, equals('Kate'));
        expect(actual['kate'].nested, isNotNull);
        expect(actual['kate'].nested.group, equals('cats'));
      });

      test('primitives', () {
        expect(Converter.read<int>(0, ConversionSpec.toValue()), equals(0));
        expect(Converter.read<double>(1.5, ConversionSpec.toValue()), equals(1.5));
        expect(Converter.read<bool>(true, ConversionSpec.toValue()), isTrue);
        expect(Converter.read<String>('Bob', ConversionSpec.toValue()), equals('Bob'));
      });

      test('mapOfLists', () {
        final json = {
          'cats': [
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
          ],
        };
        final actual = Converter.read<Map>(json, ConversionSpecs.map(ConversionSpecs.list(TestObject.spec)));

        expect(actual, isMap);
        expect(actual['cats'], isList);
        expect(actual['cats'], hasLength(2));
        expect(actual['cats'][0], isA<TestObject>());
        expect(actual['cats'][0].id, equals(0));
        expect(actual['cats'][0].name, equals('Bob'));
        expect(actual['cats'][0].nested.group, equals('cats'));
        expect(actual['cats'][1], isA<TestObject>());
        expect(actual['cats'][1].id, equals(1));
        expect(actual['cats'][1].name, equals('Kate'));
        expect(actual['cats'][1].nested.group, equals('cats'));
      });

      test('wrongSpecForObject', () {
        final json = [
          {
            'id': 0,
            'name': 'Bob',
            'nested': {'group': 'cats'},
          },
        ];

        expect(
          () => Converter.read<TestObject>(json, TestObject.spec),
          throwsArgumentErrorWithMessage('ToObjectConversionSpec can only be applied to maps, not List'),
        );
        expect(
          () => Converter.read<TestObject>(0, TestObject.spec),
          throwsArgumentErrorWithMessage('ToObjectConversionSpec can only be applied to maps, not int'),
        );
      });

      test('wrongSpecForNestedObject', () {
        final json = {
          'id': 0,
          'name': 'Bob',
          'nested': ['cats'],
        };

        expect(
          () => Converter.read<TestObject>(json, TestObject.spec),
          throwsArgumentErrorWithMessage('ToObjectConversionSpec can only be applied to maps, not List'),
        );
      });

      test('wrongSpecForList', () {
        final json = {
          'id': 0,
          'name': 'Bob',
          'nested': {'group': 'cats'},
        };

        expect(
          () => Converter.read<List<TestObject>>(json, ConversionSpecs.list(TestObject.spec)),
          throwsArgumentErrorWithMessage('ToListConversionSpec can only be applied to iterables, not Map'),
        );
      });

      test('wrongSpecForMap', () {
        final json = [
          {
            'id': 0,
            'name': 'Bob',
            'nested': {'group': 'cats'},
          },
        ];

        expect(
          () => Converter.read<Map>(json, ConversionSpecs.map(TestObject.spec)),
          throwsArgumentErrorWithMessage('ToMapConversionSpec can only be applied to maps, not List'),
        );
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

      final actual = Converter.write(object, TestObject.spec);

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

      final actual = Converter.write(objects, ConversionSpecs.list(TestObject.spec));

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

      final actual = Converter.write(objects, ConversionSpecs.map(TestObject.spec));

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

    test('primitives', () {
      expect(Converter.write(0, ConversionSpec.toValue()), equals(0));
      expect(Converter.write(1.5, ConversionSpec.toValue()), equals(1.5));
      expect(Converter.write(true, ConversionSpec.toValue()), isTrue);
      expect(Converter.write('Bob', ConversionSpec.toValue()), equals('Bob'));
      expect(Converter.write(null, ConversionSpec.toValue()), isNull);
      expect(Converter.write([1, 2], ConversionSpecs.list(ConversionSpec.toValue())), equals([1, 2]));
    });

    test('mapOfLists', () {
      final objects = {
        'cats': [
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
        ],
      };

      final actual = Converter.write(objects, ConversionSpecs.map(ConversionSpecs.list(TestObject.spec)));

      expect(
        actual,
        equals({
          'cats': [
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
          ],
        }),
      );
    });
  });
}

class TestObject {
  static final ConversionSpec spec = ConversionSpec.toObject(
    fields: [
      Field.named('id', int, (o) => o.id),
      Field.named('name', String, (o) => o.name),
      Field.named('nested', TestObject2, (o) => o.nested, spec: TestObject2.spec),
    ],
    creator: TestObject.new,
  );

  final int id;
  final String name;
  final TestObject2 nested;

  TestObject({required this.id, required this.name, required this.nested});
}

class TestObject2 {
  static final ConversionSpec spec = ConversionSpec.toObject(
    fields: [Field.named('group', String, (o) => o.group)],
    creator: TestObject2.new,
  );

  final String group;

  TestObject2({required this.group});
}
