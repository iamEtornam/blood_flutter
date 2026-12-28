/// Words that can't be a Dart name, or that generated code relies on.
const _reserved = {
  // Reserved words.
  'assert', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue',
  'default', 'do', 'else', 'enum', 'extends', 'false', 'final', 'finally',
  'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super',
  'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'when', 'while',
  'with', 'yield',
  // Built-in identifiers, which can't name a type.
  'abstract', 'as', 'covariant', 'deferred', 'dynamic', 'export', 'extension',
  'external', 'factory', 'get', 'implements', 'import', 'interface', 'late',
  'library', 'mixin', 'operator', 'part', 'required', 'set', 'static',
  'typedef',
  // Members of every object.
  'hashCode', 'noSuchMethod', 'runtimeType', 'toString',
  // The parts of dart:core that generated code uses.
  'bool', 'double', 'int', 'override', 'Enum', 'FormatException', 'Function',
  'Future', 'List', 'Map', 'Object', 'Record', 'Set', 'String',
};

String _safe(String name) => _reserved.contains(name) ? '${name}_' : name;

/// The Dart name for a Blood function, field or parameter.
String memberName(String name) {
  final words = name.split('_').where((w) => w.isNotEmpty).toList();
  final camel = [
    for (final (i, w) in words.indexed)
      i == 0 ? w : w[0].toUpperCase() + w.substring(1),
  ].join();
  return _safe(camel.startsWith(RegExp('[A-Za-z]')) ? camel : 'n$camel');
}

/// The Dart name for a variant of an enum without data.
String enumValueName(String name) {
  final lower = name == name.toUpperCase()
      ? name.toLowerCase()
      : name[0].toLowerCase() + name.substring(1);
  final result = memberName(lower);
  return const {'index', 'values'}.contains(result) ? '${result}_' : result;
}

/// The Dart name for a Blood struct or enum.
String typeName(String name) {
  final public = name.replaceFirst(RegExp('^_+'), '');
  return _safe(public.startsWith(RegExp('[A-Za-z]')) ? public : 'T$public');
}
