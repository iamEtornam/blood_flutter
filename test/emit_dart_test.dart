@TestOn('mac-os')
library;

import 'dart:io';

import 'package:blood_flutter/src/compiler.dart';
import 'package:blood_flutter/src/emit_dart.dart';
import 'package:blood_flutter/src/schema.dart';
import 'package:test/test.dart';

import 'golden.dart';

const u8 = IntType(8, signed: false);

FunctionDef fn(
  String name, {
  List<Param> params = const [],
  BloodType? result,
}) => FunctionDef(name, params, result ?? const UnitType(), const [], '');

Schema schema(List<FunctionDef> functions, [List<TypeDef> types = const []]) =>
    Schema(functions, {for (final t in types) t.name: t}, const []);

void main() {
  test('matches the expected files', () async {
    final files = emitDart(
      await readSchema(await BloodCompiler.find(), 'test/fixtures/demo/blood'),
      'demo',
    );
    expect(files.keys, {'api.g.dart', 'other.g.dart', 'blood_bridge.g.dart'});
    for (final MapEntry(key: name, value: text) in files.entries) {
      expect(text, startsWith(generatedHeader));
      expectGolden('test/fixtures/demo/lib/src/blood/$name', text);
    }
  });

  test('awkward names still give Dart that analyzes cleanly', () async {
    final names = ['bridge', 'r', 'w', 'ffi', 'other', 'self', 'values', 'int'];
    final fields = [for (final n in names) Field(n, u8)];
    final types = [
      StructDef('api.Object', '', fields),
      StructDef('api.List', '', []),
      EnumDef('api.Future', '', [
        Variant('Values', [], named: false),
        Variant('Index', [], named: false),
      ]),
      EnumDef('api.Map', '', [
        Variant('Object', fields, named: true),
        Variant('Pair', [Field('0', u8), Field('1', u8)], named: false),
      ]),
    ];
    final all = <BloodType>[
      for (final t in types) NamedType(t.name),
      const MapType(
        StrType(),
        ListType(OptionType(TupleType([u8, StrType()]))),
      ),
      const OptionType(SetType(BoolType())),
      const TupleType([BytesType(), FloatType(32), OptionType(StrType())]),
    ];
    final functions = [
      for (final n in names)
        fn(
          'api.$n',
          params: [for (final p in names) (name: p, type: u8, move: false)],
          result: u8,
        ),
      for (final (i, type) in all.indexed)
        FunctionDef(
          'api.sub.take$i',
          [(name: 'x', type: type, move: true)],
          type,
          ['api.Object', 'api.Future', 'api.Map'],
          'Line one.\n\nLine two.',
        ),
    ];
    final temp = Directory.systemTemp.createTempSync('blood_flutter_');
    addTearDown(() => temp.deleteSync(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync('''
name: awkward
environment: {sdk: ^3.14.0}
dependencies: {blood_flutter: {path: ${Directory.current.path}}}
''');
    emitDart(schema(functions, types), 'awkward').forEach((name, text) {
      File('${temp.path}/lib/src/blood/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    });
    await runTool('dart', ['pub', 'get', '--offline'], cwd: temp.path);
    await runTool('dart', ['analyze', '--fatal-infos'], cwd: temp.path);
  });

  test('name collisions are errors that name both sides', () {
    Matcher collision(String a, String b) => throwsA(
      isA<BloodToolError>().having(
        (e) => e.message,
        'message',
        allOf(contains(a), contains(b)),
      ),
    );
    final shape = EnumDef('api.Shape', '', [
      Variant('Circle', [Field('0', u8)], named: false),
    ]);
    for (final (functions, types, a, b) in [
      ([fn('api.foo'), fn('api.foo_async')], <TypeDef>[], 'foo', 'foo_async'),
      ([fn('api.a_b'), fn('api.aB')], <TypeDef>[], 'api.a_b', 'api.aB'),
      (
        [fn('api.f')],
        [shape, StructDef('api.ShapeCircle', '', [])],
        'api.Shape.Circle',
        'api.ShapeCircle',
      ),
      ([fn('a.b.f'), fn('a_b.f')], <TypeDef>[], 'a.b', 'a_b'),
      ([fn('blood_bridge.f')], <TypeDef>[], 'blood_bridge', 'reserved'),
      (
        [fn('api.f')],
        [
          StructDef('api.S', '', [Field('u8', u8), Field('u8_', u8)]),
        ],
        'api.S.u8',
        'api.S.u8_',
      ),
      (
        [
          fn(
            'api.f',
            params: [
              (name: 'x_y', type: u8, move: false),
              (name: 'xY', type: u8, move: false),
            ],
          ),
        ],
        <TypeDef>[],
        'x_y',
        'xY',
      ),
    ]) {
      expect(() => emitDart(schema(functions, types), 'demo'), collision(a, b));
    }
  });
}
