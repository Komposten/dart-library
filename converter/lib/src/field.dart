import 'package:converter/src/conversion_spec.dart';

class Field {
  final String name;
  final Symbol symbol;
  final Type type;
  final bool positional;
  final Function(dynamic) getter;
  final ConversionSpec spec;

  Field.positional(this.name, this.type, this.getter, {ConversionSpec? spec})
    : spec = spec ?? ConversionSpec.toValue(),
      symbol = Symbol(name),
      positional = true;

  Field.named(this.name, this.type, this.getter, {ConversionSpec? spec})
    : spec = spec ?? ConversionSpec.toValue(),
      symbol = Symbol(name),
      positional = false;
}
