import 'package:blood_flutter/src/compiler.dart';
import 'package:blood_flutter/src/schema.dart';
import 'package:test/test.dart';

typedef Json = Map<String, Object?>;

/// Builds compiler output from `name: signature` pairs, giving every struct
/// and enum a derived Pack unless [noPack] names it.
Schema parse(
  Map<String, String> sigs, {
  Map<String, List<Json>> members = const {},
  Map<String, String> docs = const {},
  Set<String> noPack = const {},
  List<Json> extra = const [],
}) {
  String kind(String sig) => sig.contains('fn ')
      ? 'fn'
      : sig.contains('struct ')
      ? 'struct'
      : 'enum';
  final map = <Json>[
    for (final MapEntry(key: name, value: sig) in sigs.entries) ...[
      {'name': name, 'kind': kind(sig), 'sig': sig},
      if (kind(sig) != 'fn' && !noPack.contains(name))
        {
          'name': name.replaceFirstMapped(
            RegExp(r'\w+$'),
            (m) => 'Pack_for_${m[0]}',
          ),
          'kind': 'impl',
          'sig': 'impl bind.Pack for $name',
        },
    ],
    ...extra,
  ];
  return parseSchema(
    {'sigs': map},
    {
      'ok': true,
      'items': [
        for (final MapEntry(key: name, value: sig) in sigs.entries)
          {
            'name': name,
            'sig': sig,
            'doc': docs[name] ?? '',
            'member_docs': members[name] ?? const <Json>[],
          },
      ],
    },
  );
}

Json field(String name, [String? type, String doc = '']) => {
  'name': name,
  'ty': ?type,
  'doc': doc,
};

const ok = {'api.ok': 'pub fn ok()'};

/// The single warning produced by adding [sigs] to a valid API.
String refusal(
  Map<String, String> sigs, {
  Map<String, List<Json>> members = const {},
  Set<String> noPack = const {},
}) {
  final schema = parse({...ok, ...sigs}, members: members, noPack: noPack);
  expect(schema.functions.map((f) => f.name), ['api.ok']);
  return schema.warnings.single;
}

void main() {
  const person = {'api.P': 'pub struct P'};
  final personField = {
    'api.P': [field('a', 'u8')],
  };

  test('refuses what it cannot bridge, saying why', () {
    for (final (name, sig, reason) in [
      ('clock', 'clock() -> u64 needs { std.sys.Clock }', 'uses services'),
      ('generic', 'generic<T: Copy>(x: T) -> T', 'generic'),
      ('poke', 'poke(mut n: u8)', 'mut'),
      ('floats', 'floats(v: [f64]) -> f64', '[f64]'),
      ('floats', 'floats(v: Vec<[u8]>)', '[u8]'),
      ('part', 'part(v: [u8]) -> [u8]', '[u8]'),
      ('nested', 'nested(o: Option<Option<u8>>)', 'nested Option'),
      ('fkey', 'fkey(m: Map<f64, u8>)', 'map key'),
      ('fkey', 'fkey(m: Set<Vec<u8>>)', 'map key'),
      ('other', 'other(i: image.Image)', 'image.Image'),
      ('other', 'other(i: Missing)', 'Missing'),
      ('four', 'four(t: (u8, u8, u8, u8))', 'tuple'),
      ('look', 'look(i: view P)', 'view P'),
      ('lend', 'lend(i: P) -> P from { i }', 'from { i }'),
      ('call', 'call(f: fn(u8) -> u8)', 'fn'),
      ('arr', 'arr(f: [u8; 4])', '[u8; 4]'),
      ('stdfail', 'stdfail() fails { std.Malformed }', 'std.Malformed'),
    ]) {
      final warning = refusal({
        ...person,
        'api.$name': 'pub fn $sig',
      }, members: personField);
      expect(warning, startsWith('api.$name: '), reason: sig);
      expect(warning, contains(reason), reason: sig);
    }
    expect(
      refusal({
        ...person,
        'api.P.show': 'pub fn P.show(p: P) -> str',
      }, members: personField),
      allOf(startsWith('api.P.show: '), contains('method')),
    );
  });

  test('refuses types without a derived Pack', () {
    final sigs = {
      ...ok,
      'api.P': 'pub struct P',
      'api.np': 'pub fn np(p: P) -> u8',
    };
    final handWritten = {
      'name': 'api.bind_Pack_for_P',
      'kind': 'impl',
      'sig': 'impl bind.Pack for api.P',
    };
    for (final extra in <List<Json>>[
      [],
      [handWritten],
    ]) {
      final schema = parse(
        sigs,
        members: personField,
        noPack: {'api.P'},
        extra: extra,
      );
      expect(schema.warnings.single, contains('@derive(bind.Pack)'));
    }
  });

  test('refuses types that are not pub or are generic', () {
    expect(
      refusal({'api.P': 'struct P', 'api.f': 'pub fn f(p: P)'}),
      contains('pub'),
    );
    expect(
      refusal({'api.P': 'pub struct P<T>', 'api.f': 'pub fn f(p: P<u8>)'}),
      contains('api.f'),
    );
  });

  test('a bad field refuses the functions that reach it', () {
    final warning = refusal(
      {
        'api.Outer': 'pub struct Outer',
        'api.Inner': 'pub struct Inner',
        'api.f': 'pub fn f(o: Outer)',
      },
      members: {
        'api.Outer': [field('inner', 'std.Vec<api.Inner>')],
        'api.Inner': [field('cb', 'fn(u8) -> u8')],
      },
    );
    expect(warning, allOf(startsWith('api.f: '), contains('api.Inner.cb')));
  });

  test('ignores unmarked functions silently', () {
    final schema = parse({...ok, 'api.hidden': 'fn api.hidden(x: [f64])'});
    expect(schema.functions, hasLength(1));
    expect(schema.warnings, isEmpty);
  });

  test('a bare name means its own namespace first', () {
    final schema = parse(
      {
        'api.P': 'pub struct P',
        'other.P': 'pub struct P',
        'other.f': 'pub fn f(p: P) -> api.P',
      },
      members: {
        'api.P': [field('a', 'u8')],
        'other.P': [field('b', 'u8')],
      },
    );
    final f = schema.functions.single;
    expect('${f.params.single.type}', 'other.P');
    expect('${f.result}', 'api.P');
  });

  test('parses parameters, results, defaults and failures', () {
    final schema = parse(
      {
        'api.E': 'pub enum E',
        'api.a': 'pub fn a(x: u8 = 4, move s: str = "a, (b", t: (u8, str))',
        'api.b': 'pub fn b() fails { E, other.F }',
        'api.c': 'pub fn c() -> Map<str, Vec<Option<(bool, f32)>>> fails { E }',
        'other.F': 'pub struct F',
      },
      members: {
        'api.E': [field('X')],
      },
    );
    final [a, b, c] = schema.functions;
    expect(a.params.map((p) => '${p.move} ${p.name} ${p.type}'), [
      'false x u8',
      'true s str',
      'false t (u8, str)',
    ]);
    expect(a.result, isA<UnitType>());
    expect(b.result, isA<UnitType>());
    expect(b.fails, ['api.E', 'other.F']);
    expect('${c.result}', 'Map<str, Vec<Option<(bool, f32)>>>');
    expect(schema.warnings, isEmpty);
  });

  test('parses struct fields and enum variants with docs', () {
    final schema = parse(
      {
        'api.P': 'pub struct P',
        'api.E': 'pub enum E',
        'api.f': 'pub fn f(p: P) -> E',
      },
      docs: {'api.P': 'A P.', 'api.f': 'Does f.'},
      members: {
        'api.P': [field('raw', 'std.Vec<u8>', 'The bytes.')],
        'api.E': [
          field('A'),
          field('B', '(u8, str)', 'A pair.'),
          field('C', '{ q: i8, r: std.Set<str> }'),
        ],
      },
    );
    expect(schema.functions.single.doc, 'Does f.');
    final p = schema.types['api.P'] as StructDef;
    expect(p.doc, 'A P.');
    expect(p.fields.single.type, isA<BytesType>());
    expect(p.fields.single.doc, 'The bytes.');
    final [a, b, c] = (schema.types['api.E'] as EnumDef).variants;
    expect(a.fields, isEmpty);
    expect(
      (b.named, b.doc, b.fields.map((f) => '${f.type}').toList()),
      (false, 'A pair.', ['u8', 'str']),
    );
    expect(c.named, isTrue);
    expect(c.fields.map((f) => f.name), ['q', 'r']);
  });

  test('keeps only reachable types and stops at recursive ones', () {
    final schema = parse(
      {
        'api.Tree': 'pub struct Tree',
        'api.Unused': 'pub struct Unused',
        'api.f': 'pub fn f(t: Tree)',
      },
      members: {
        'api.Tree': [field('kids', 'std.Vec<Tree>')],
      },
    );
    expect(schema.types.keys, ['api.Tree']);
  });

  test('refuses more than 253 failure types', () {
    final errors = [for (var i = 0; i < 254; i++) 'E$i'];
    final sigs = {
      for (final e in errors) 'api.$e': 'pub struct $e',
      'api.f': 'pub fn f() fails { ${errors.join(', ')} }',
    };
    expect(refusal(sigs), contains('253'));
  });

  test('an API with nothing to bridge is an error', () {
    expect(
      () => parse({'api.f': 'pub fn f(v: [f64])'}),
      throwsA(
        isA<BloodToolError>().having(
          (e) => e.message,
          'message',
          allOf(contains('pub fn'), contains('[f64]')),
        ),
      ),
    );
  });

  test('accepts the flat shape Blood prints for one symbol', () {
    final schema = parseSchema(
      {
        'sigs': [
          {'name': 'api.ok', 'kind': 'fn', 'sig': 'pub fn ok()'},
        ],
      },
      {
        'ok': true,
        'name': 'api.ok',
        'sig': 'pub fn ok()',
        'doc': 'Fine.',
        'member_docs': <Object?>[],
      },
    );
    expect(schema.functions.single.doc, 'Fine.');
  });

  test('the hash follows the data format, not the docs', () {
    int hash(List<Json> fields, {String doc = '', String fails = ''}) => parse(
      {'api.P': 'pub struct P', 'api.f': 'pub fn f(p: P)$fails'},
      docs: {'api.f': doc},
      members: {'api.P': fields},
    ).hash;
    final a = field('a', 'u8'), b = field('b', 'u8');
    final base = hash([a, b]);
    expect(hash([a, b], doc: 'New words.'), base);
    expect(hash([field('a', 'u8', 'Doc.'), b]), base);
    expect({
      base,
      hash([b, a]),
      hash([a, field('c', 'u8')]),
      hash([a, field('b', 'u16')]),
      hash([a]),
      hash([a, b], fails: ' fails { P }'),
    }, hasLength(6));
    expect(base, isNonNegative);
  });
}
