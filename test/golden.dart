import 'dart:io';

import 'package:test/test.dart';

/// Compares [actual] with a checked-in file.
///
/// Run with `UPDATE_GOLDEN=1` to rewrite the files.
void expectGolden(String path, String actual) {
  final file = File('$path');
  if (Platform.environment['UPDATE_GOLDEN'] == '1') {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(actual);
  }
  expect(actual, file.existsSync() ? file.readAsStringSync() : 'no $path');
}
