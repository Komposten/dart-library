import 'dart:typed_data';

import 'package:pdf_parser/src/lexer.dart';
import 'package:pdf_parser/src/objects.dart';
import 'package:test/test.dart';

PdfLexer lexerFor(String text) => PdfLexer(Uint8List.fromList(text.codeUnits));

void main() {
  group('PdfLexer values', () {
    test('booleans and null', () {
      expect(lexerFor('true').parseValue(), isTrue);
      expect(lexerFor('false').parseValue(), isFalse);
      expect(lexerFor('null').parseValue(), isNull);
    });

    test('numbers', () {
      expect(lexerFor('42').parseValue(), 42);
      expect(lexerFor('-7').parseValue(), -7);
      expect(lexerFor('+3').parseValue(), 3);
      expect(lexerFor('3.14').parseValue(), 3.14);
      expect(lexerFor('.5').parseValue(), 0.5);
      expect(lexerFor('5.').parseValue(), 5.0);
      expect(lexerFor('1e3').parseValue(), 1000.0);
    });

    test('names with hex escapes', () {
      expect(lexerFor('/Name').parseValue(), 'Name');
      expect(lexerFor('/A#20B').parseValue(), 'A B');
      expect(lexerFor('/F#2fG').parseValue(), 'F/G');
    });

    test('literal strings with escapes and nesting', () {
      expect(
        (lexerFor(r'(Hello \(world\) \\ \101)').parseValue() as PdfString)
            .toText(),
        'Hello (world) \\ A',
      );
      expect(
        (lexerFor('(a (nested) b)').parseValue() as PdfString).toText(),
        'a (nested) b',
      );
      expect(
        (lexerFor('(line1\\\nline2)').parseValue() as PdfString).toText(),
        'line1line2',
      );
      expect((lexerFor('(a\r\nb)').parseValue() as PdfString).toText(), 'a\nb');
    });

    test('hex strings', () {
      expect(
        (lexerFor('<48656C6C6F>').parseValue() as PdfString).toText(),
        'Hello',
      );
      expect(
        (lexerFor('<48 65 6C 6C 6F>').parseValue() as PdfString).toText(),
        'Hello',
      );
      expect((lexerFor('<4>').parseValue() as PdfString).bytes, [0x40]);
    });

    test('arrays and dictionaries', () {
      final array =
          lexerFor('[1 2.5 /Name (str) [3] << /K 4 >>]').parseValue() as List;
      expect(array, hasLength(6));
      expect(array[0], 1);
      expect(array[1], 2.5);
      expect(array[2], 'Name');
      expect((array[3] as PdfString).toText(), 'str');
      expect(array[4], [3]);
      expect((array[5] as Map)['K'], 4);
    });

    test('indirect references', () {
      expect(lexerFor('12 0 R').parseValue(), const PdfRef(12, 0));
      expect(lexerFor('1 2').parseValue(), 1);
      final array = lexerFor('[1 0 R 2 3 R]').parseValue() as List;
      expect(array[0], const PdfRef(1, 0));
      expect(array[1], const PdfRef(2, 3));
    });

    test('comments and whitespace', () {
      final value = lexerFor('% comment\n 42 % another\n').parseValue();
      expect(value, 42);
    });
  });

  group('PdfLexer indirect objects', () {
    test('parses a simple object', () {
      final lexer = lexerFor('5 0 obj << /Type /Test /Value 42 >> endobj');
      final obj = lexer.parseIndirectObject();
      expect(obj.number, 5);
      expect(obj.generation, 0);
      expect((obj.value as Map)['Type'], 'Test');
      expect((obj.value as Map)['Value'], 42);
    });

    test('parses a stream with direct length', () {
      final lexer = lexerFor(
        '1 0 obj << /Length 5 >> stream\nHello\nendstream endobj',
      );
      final obj = lexer.parseIndirectObject();
      final stream = obj.value as PdfStream;
      expect(String.fromCharCodes(stream.data), 'Hello');
    });

    test('parses a stream with indirect length', () {
      final lexer = lexerFor(
        '1 0 obj << /Length 2 0 R >> stream\nHello\nendstream endobj',
      );
      final obj = lexer.parseIndirectObject(
        resolveLength: (ref) => ref.number == 2 ? 5 : null,
      );
      final stream = obj.value as PdfStream;
      expect(String.fromCharCodes(stream.data), 'Hello');
    });

    test('falls back to scanning when length is wrong', () {
      final lexer = lexerFor(
        '1 0 obj << /Length 99 >> stream\nHello\nendstream endobj',
      );
      final obj = lexer.parseIndirectObject();
      final stream = obj.value as PdfStream;
      expect(String.fromCharCodes(stream.data), 'Hello');
    });

    test('parses a stream with missing length', () {
      final lexer = lexerFor('1 0 obj << >> stream\nHello\nendstream endobj');
      final obj = lexer.parseIndirectObject();
      final stream = obj.value as PdfStream;
      expect(String.fromCharCodes(stream.data), 'Hello');
    });

    test('fallback scan ignores endstream not followed by endobj', () {
      final lexer = lexerFor(
        '1 0 obj << /Length 99 >> stream\nHello endstream world\n'
        'endstream endobj',
      );
      final obj = lexer.parseIndirectObject();
      final stream = obj.value as PdfStream;
      expect(String.fromCharCodes(stream.data), 'Hello endstream world');
    });
  });
}
