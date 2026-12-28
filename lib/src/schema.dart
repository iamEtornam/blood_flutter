import 'dart:convert';
import 'dart:io';

import 'compiler.dart';

/// Changes whenever generated code changes incompatibly.
const generatorVersion = 1;

/// A Blood type that can cross the bridge. `toString` gives Blood syntax.
sealed class BloodType {
  const BloodType();
}

final class IntType extends BloodType {
  const IntType(this.bits, {required this.signed});
  final int bits;
  final bool signed;
  @override
  String toString() => '${signed ? 'i' : 'u'}$bits';
}

final class FloatType extends BloodType {
  const FloatType(this.bits);
  final int bits;
  @override
  String toString() => 'f$bits';
}

final class BoolType extends BloodType {
  const BoolType();
  @override
  String toString() => 'bool';
}

final class StrType extends BloodType {
  const StrType();
  @override
  String toString() => 'str';
}

/// `Vec<u8>`, or `[u8]` as a parameter.
final class BytesType extends BloodType {
  const BytesType();
  @override
  String toString() => 'Vec<u8>';
}

final class ListType extends BloodType {
  const ListType(this.item);
  final BloodType item;
  @override
  String toString() => 'Vec<$item>';
}

final class OptionType extends BloodType {
  const OptionType(this.item);
  final BloodType item;
  @override
  String toString() => 'Option<$item>';
}

final class MapType extends BloodType {
  const MapType(this.key, this.value);
  final BloodType key, value;
  @override
  String toString() => 'Map<$key, $value>';
}

final class SetType extends BloodType {
  const SetType(this.key);
  final BloodType key;
  @override
  String toString() => 'Set<$key>';
}

final class TupleType extends BloodType {
  const TupleType(this.items);
  final List<BloodType> items;
  @override
  String toString() => '(${items.join(', ')})';
}

/// A struct or enum, by full name.
final class NamedType extends BloodType {
  const NamedType(this.name);
  final String name;
  @override
  String toString() => name;
}

/// The result of a function that returns nothing.
final class UnitType extends BloodType {
  const UnitType();
  @override
  String toString() => '()';
}

class Field {
  Field(this.name, this.type, [this.doc = '']);
  final String name;
  final BloodType type;
  final String doc;
}

sealed class TypeDef {
  TypeDef(this.name, this.doc);

  /// The full name, such as `api.Person`.
  final String name;
  final String doc;
}

final class StructDef extends TypeDef {
  StructDef(super.name, super.doc, this.fields);
  final List<Field> fields;
}

final class EnumDef extends TypeDef {
  EnumDef(super.name, super.doc, this.variants);
  final List<Variant> variants;
}

class Variant {
  Variant(this.name, this.fields, {required this.named, this.doc = ''});
  final String name;
  final List<Field> fields;

  /// Whether the variant is written `{ name: type }` rather than `(type)`.
  final bool named;
  final String doc;
}

typedef Param = ({String name, BloodType type, bool move});

class FunctionDef {
  FunctionDef(this.name, this.params, this.result, this.fails, this.doc);

  /// The full name, such as `api.admit`.
  final String name;
  final List<Param> params;
  final BloodType result;

  /// Full names of the types in `fails`, in order.
  final List<String> fails;
  final String doc;
}

/// Everything in a Blood package that can be called from Dart.
class Schema {
  Schema(this.functions, this.types, this.warnings);

  /// Sorted by name.
  final List<FunctionDef> functions;

  /// The structs and enums [functions] use, by full name and sorted.
  final Map<String, TypeDef> types;

  /// One line for each `pub` function that was skipped.
  final List<String> warnings;

  /// Identifies the data format. Doc comments don't affect it.
  late final int hash = _fnv1a(_canonical()) & 0x7FFFFFFFFFFFFFFF;

  String _canonical() {
    String fields(List<Field> f) =>
        f.map((f) => '${f.name}: ${f.type}').join(', ');
    return [
      'generator $generatorVersion',
      for (final f in functions)
        'fn ${f.name}(${f.params.map((p) => '${p.name}: ${p.type}').join(', ')})'
            ' -> ${f.result} fails {${f.fails.join(', ')}}',
      for (final t in types.values)
        switch (t) {
          StructDef() => 'struct ${t.name} {${fields(t.fields)}}',
          EnumDef() =>
            'enum ${t.name} {'
                '${t.variants.map((v) => '${v.name}${v.named}(${fields(v.fields)})').join(', ')}}',
        },
    ].join('\n');
  }
}

int _fnv1a(String text) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(text)) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return hash;
}

/// Asks the compiler for the public API of the `api` package in [bloodDir].
Future<Schema> readSchema(BloodCompiler blood, String bloodDir) async {
  _checkPin(File('$bloodDir/workspace.blood'));
  // `map` succeeds even when function bodies have errors, so check first.
  await blood.run(['check', 'api'], cwd: bloodDir);
  final map = _json(
    await blood.run(['map', '--sig', '--json', 'api'], cwd: bloodDir),
  );
  final names = [
    for (final s in _objects(map['sigs']))
      if (const {'fn', 'struct', 'enum'}.contains(s['kind']) &&
          (s['sig'] as String).startsWith('pub '))
        s['name'] as String,
  ];
  if (names.isEmpty) return parseSchema(map, const {});
  final show = await blood.run([
    'show',
    '--sig',
    '--docs',
    '--json',
    ...names,
  ], cwd: bloodDir);
  return parseSchema(map, _json(show));
}

void _checkPin(File workspace) {
  if (!workspace.existsSync()) {
    throw BloodToolError(
      '${workspace.path} is missing. Run: dart run blood_flutter init',
    );
  }
  final pin = RegExp(r'toolchain:\s*"([^"]*)"')
      .firstMatch(workspace.readAsStringSync())?[1];
  if (pin == supportedBloodVersion) return;
  throw BloodToolError(
    '${workspace.path} ${pin == null ? 'does not pin a Blood version' : 'asks for Blood $pin'}, '
    'but this version of blood_flutter works only with Blood '
    '$supportedBloodVersion. Set toolchain: "$supportedBloodVersion" there.',
  );
}

Map<String, Object?> _json(String text) {
  try {
    return jsonDecode(text) as Map<String, Object?>;
  } on Object {
    throw BloodToolError('Blood printed something unexpected:\n$text');
  }
}

List<Map<String, Object?>> _objects(Object? list) =>
    (list as List<Object?>? ?? const []).cast<Map<String, Object?>>();

/// Turns the output of `blood map` and `blood show` into a [Schema].
Schema parseSchema(Map<String, Object?> map, Map<String, Object?> show) {
  final items = show.containsKey('items') ? _objects(show['items']) : [show];
  final reader = _Reader(
    {
      for (final s in _objects(map['sigs']))
        s['name'] as String: s['sig'] as String,
    },
    {
      for (final item in items)
        if (item['name'] case final String name) name: item,
    },
  );
  final functions = <FunctionDef>[];
  final types = <String, TypeDef>{};
  final warnings = <String>[];
  for (final name in reader.sigs.keys.toList()..sort()) {
    if (!reader.sigs[name]!.startsWith('pub fn ')) continue;
    try {
      final reached = <String, TypeDef>{};
      functions.add(reader.function(name, reached));
      types.addAll(reached);
    } on _Refused catch (e) {
      warnings.add('$name: ${e.reason}');
    }
  }
  if (functions.isEmpty) {
    throw BloodToolError(
      [
        'There is nothing to call from Dart. '
            'Add a pub fn to the api package.',
        ...warnings,
      ].join('\n'),
    );
  }
  return Schema(functions, {
    for (final name in types.keys.toList()..sort()) name: types[name]!,
  }, warnings);
}

class _Refused implements Exception {
  _Refused(this.reason);
  final String reason;
}

class _Reader {
  _Reader(this.sigs, this.items);

  /// Signatures of every symbol in the package, by full name.
  final Map<String, String> sigs;

  /// Details of the `pub` ones, by full name.
  final Map<String, Map<String, Object?>> items;

  String _doc(Map<String, Object?> item) => item['doc'] as String? ?? '';

  /// Parses one function and adds every type it uses to [reached].
  FunctionDef function(String name, Map<String, TypeDef> reached) {
    final p = _SigParser(sigs[name]!, 'pub fn '.length);
    final shortName = p.path();
    if (shortName.contains('.')) {
      throw _Refused('it is a method. Only plain functions can be called');
    }
    if (p.peek('<')) throw _Refused('it is generic');
    final namespace = name.substring(0, name.length - shortName.length - 1);
    BloodType resolve(_Syntax s) => _resolve(s, namespace);

    final params = <Param>[];
    p.expect('(');
    while (!p.accept(')')) {
      if (p.word('mut')) {
        throw _Refused(
          'it changes a mut parameter, and Dart would not see the change',
        );
      }
      final move = p.word('move');
      final param = p.path();
      p.expect(':');
      final syntax = p.type();
      if (p.accept('=')) p.skipDefault();
      if (move && syntax.isByteSlice) {
        throw _Refused('it takes $param: [u8] with move. Use Vec<u8> instead');
      }
      if (!p.peek(')')) p.expect(',');
      final type = syntax.isByteSlice ? const BytesType() : resolve(syntax);
      params.add((name: param, type: type, move: move));
    }
    var result = const UnitType() as BloodType;
    if (p.accept('->')) {
      final syntax = p.type();
      if (syntax.text != '()') result = resolve(syntax);
    }
    final fails = <String>[];
    while (!p.done) {
      if (p.word('needs')) {
        throw _Refused('it uses services (${p.rest()})');
      } else if (p.word('fails')) {
        p.expect('{');
        while (!p.accept('}')) {
          final syntax = p.type();
          final type = resolve(syntax);
          if (type is! NamedType) throw _Refused('it fails with $syntax');
          fails.add(type.name);
          if (!p.peek('}')) p.expect(',');
        }
      } else {
        throw _Refused('"${p.rest()}" is not supported');
      }
    }
    if (fails.length > 253) {
      throw _Refused('it can fail with more than 253 types');
    }
    for (final param in params) {
      _reach(param.type, reached);
    }
    _reach(result, reached);
    for (final f in fails) {
      _reach(NamedType(f), reached);
    }
    return FunctionDef(name, params, result, fails, _doc(items[name]!));
  }

  /// Adds the definitions [type] needs to [reached].
  void _reach(BloodType type, Map<String, TypeDef> reached) {
    switch (type) {
      case ListType(:final item) || OptionType(:final item):
        _reach(item, reached);
      case MapType(:final value):
        _reach(value, reached);
      case TupleType(:final items):
        for (final item in items) {
          _reach(item, reached);
        }
      case NamedType(:final name) when !reached.containsKey(name):
        final def = _define(name);
        reached[name] = def;
        final fields = switch (def) {
          StructDef() => def.fields,
          EnumDef() => def.variants.expand((v) => v.fields),
        };
        for (final field in fields) {
          _reach(field.type, reached);
        }
      default:
    }
  }

  TypeDef _define(String name) {
    final sig = RegExp(r'^pub (struct|enum) \w+$').firstMatch(sigs[name]!);
    final item = items[name];
    if (sig == null || item == null) {
      throw _Refused('it uses $name, which is not a plain pub struct or enum');
    }
    final dot = name.lastIndexOf('.');
    final namespace = name.substring(0, dot);
    if (!sigs.containsKey('$namespace.Pack_for_${name.substring(dot + 1)}')) {
      throw _Refused('it uses $name. Add @derive(bind.Pack) to $name');
    }
    final members = _objects(item['member_docs']);
    BloodType resolve(_Syntax syntax, String member) {
      try {
        return _resolve(syntax, namespace);
      } on _Refused catch (e) {
        throw _Refused('${e.reason} (in $name.$member)');
      }
    }

    _SigParser parser(Map<String, Object?> member) =>
        _SigParser(member['ty'] as String? ?? '', 0, '$name.${member['name']}');

    if (sig[1] == 'struct') {
      return StructDef(name, _doc(item), [
        for (final m in members)
          Field(
            m['name'] as String,
            resolve(parser(m).onlyType(), m['name'] as String),
            _doc(m),
          ),
      ]);
    }
    return EnumDef(name, _doc(item), [
      for (final m in members)
        () {
          final variant = m['name'] as String;
          final p = parser(m);
          final fields = <Field>[];
          final named = p.accept('{');
          if (named || p.accept('(')) {
            final close = named ? '}' : ')';
            while (!p.accept(close)) {
              var field = '${fields.length}';
              if (named) {
                field = p.path();
                p.expect(':');
              }
              fields.add(Field(field, resolve(p.type(), variant)));
              if (!p.peek(close)) p.expect(',');
            }
          }
          p.expectDone();
          return Variant(variant, fields, named: named, doc: _doc(m));
        }(),
    ]);
  }

  BloodType _resolve(_Syntax s, String namespace) {
    BloodType item(int i) => _resolve(s.args[i], namespace);
    BloodType key() {
      final type = item(0);
      if (type is IntType || type is BoolType || type is StrType) return type;
      throw _Refused('it uses $type as a map key or set item');
    }

    if (s.isTuple) {
      if (s.args.length case 2 || 3) {
        return TupleType([for (var i = 0; i < s.args.length; i++) item(i)]);
      }
      throw _Refused('it uses the tuple $s. Tuples can have 2 or 3 items');
    }
    final local = '$namespace.${s.name}';
    if (s.args.isEmpty && sigs.containsKey(local)) return NamedType(local);
    if (s.args.isEmpty && s.name.contains('.') && sigs.containsKey(s.name)) {
      return NamedType(s.name);
    }
    switch ((s.name.replaceFirst(RegExp(r'^std\.'), ''), s.args.length)) {
      case ('bool', 0):
        return const BoolType();
      case ('str', 0):
        return const StrType();
      case ('f32' || 'f64', 0):
        return FloatType(int.parse(s.name.substring(1)));
      case (
        'i8' || 'i16' || 'i32' || 'i64' || 'u8' || 'u16' || 'u32' || 'u64',
        0,
      ):
        return IntType(
          int.parse(s.name.substring(1)),
          signed: s.name.startsWith('i'),
        );
      case ('Vec', 1):
        final of = item(0);
        return of is IntType && of.bits == 8 && !of.signed
            ? const BytesType()
            : ListType(of);
      case ('Option', 1):
        final of = item(0);
        if (of is OptionType) throw _Refused('it uses a nested Option');
        return OptionType(of);
      case ('Map', 2):
        return MapType(key(), item(1));
      case ('Set', 1):
        return SetType(key());
    }
    throw _Refused('it uses $s, which has no Dart equivalent here');
  }
}

/// A type as written, before its names are resolved.
class _Syntax {
  _Syntax(this.name, this.args, this.text);

  /// `(` for a tuple.
  final String name;
  final List<_Syntax> args;
  final String text;

  bool get isTuple => name == '(';
  bool get isByteSlice => text == '[u8]';

  @override
  String toString() => text;
}

/// Reads the small part of Blood's syntax that appears in signatures.
///
/// Anything it doesn't know is refused, never guessed.
class _SigParser {
  _SigParser(this._text, this._at, [this._where]);

  final String _text;
  final String? _where;
  int _at;

  static final _path = RegExp(r'[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*');

  void _space() {
    while (_at < _text.length && _text[_at].trim().isEmpty) {
      _at++;
    }
  }

  bool get done {
    _space();
    return _at == _text.length;
  }

  String rest() {
    _space();
    return _text.substring(_at);
  }

  bool peek(String token) {
    _space();
    return _text.startsWith(token, _at);
  }

  bool accept(String token) {
    if (!peek(token)) return false;
    _at += token.length;
    return true;
  }

  /// Accepts [keyword] when more than a name follows from it.
  bool word(String keyword) {
    if (!peek('$keyword ')) return false;
    _at += keyword.length + 1;
    return true;
  }

  void expect(String token) {
    if (!accept(token)) _fail();
  }

  void expectDone() {
    if (!done) _fail();
  }

  Never _fail() => throw _Refused(
    '"$_text" is not supported${_where == null ? '' : ' (in $_where)'}',
  );

  /// A name, possibly with dots.
  String path() {
    _space();
    final match = _path.matchAsPrefix(_text, _at);
    if (match == null) _fail();
    _at = match.end;
    return match[0]!;
  }

  _Syntax onlyType() {
    final type = this.type();
    expectDone();
    return type;
  }

  _Syntax type() {
    _space();
    final start = _at;
    if (accept('[')) {
      final close = _text.indexOf(']', _at);
      if (close < 0) _fail();
      _at = close + 1;
      return _Syntax('[', const [], _text.substring(start, _at));
    }
    final String name;
    final args = <_Syntax>[];
    void list(String close) {
      while (!accept(close)) {
        args.add(type());
        if (!peek(close)) expect(',');
      }
    }

    if (accept('(')) {
      name = '(';
      list(')');
    } else {
      name = path();
      if (accept('<')) list('>');
    }
    return _Syntax(name, args, _text.substring(start, _at).trimRight());
  }

  /// Skips a default argument, which Dart callers always pass explicitly.
  void skipDefault() {
    var depth = 0;
    for (; _at < _text.length; _at++) {
      final c = _text[_at];
      if (c == '"') {
        for (_at++; _at < _text.length && _text[_at] != '"'; _at++) {
          if (_text[_at] == r'\') _at++;
        }
      } else if ('([{'.contains(c)) {
        depth++;
      } else if (depth == 0 && ',)'.contains(c)) {
        return;
      } else if (')]}'.contains(c)) {
        depth--;
      }
    }
    _fail();
  }
}
