import 'package:blood_flutter/src/names.dart';
import 'package:test/test.dart';

void main() {
  test('members become camelCase', () {
    expect(memberName('first_tag'), 'firstTag');
    expect(memberName('a8'), 'a8');
    expect(memberName('u8_'), 'u8');
    expect(memberName('alreadyCamel'), 'alreadyCamel');
    expect(memberName('_hidden'), 'hidden');
    expect(memberName('_1'), 'n1');
    expect(memberName('__'), 'n');
  });

  test('enum values start in lower case', () {
    expect(enumValueName('TooLong'), 'tooLong');
    expect(enumValueName('HTTP'), 'http');
    expect(enumValueName('A'), 'a');
  });

  test('names Dart needs get a trailing underscore', () {
    expect(memberName('class'), 'class_');
    expect(memberName('hash_code'), 'hashCode_');
    expect(memberName('int'), 'int_');
    expect(memberName('override'), 'override_');
    expect(enumValueName('Values'), 'values_');
    expect(enumValueName('Index'), 'index_');
    expect(typeName('String'), 'String_');
    expect(typeName('Person'), 'Person');
    expect(typeName('_Hidden'), 'Hidden');
  });
}
