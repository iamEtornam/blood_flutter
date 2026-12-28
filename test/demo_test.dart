/// Runs the demo package's own tests, which call real Blood code.
@TestOn('mac-os')
@Timeout(Duration(minutes: 5))
library;

import 'package:blood_flutter/src/compiler.dart';
import 'package:test/test.dart';

const fixture = 'test_fixtures/demo';

void main() {
  test('the demo package passes its own tests', () async {
    await runTool('dart', ['pub', 'get', '--offline'], cwd: fixture);
    await runTool('dart', ['test'], cwd: fixture);
  });
}
