import 'dart:io';

import 'package:blood_flutter/src/cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args, projectDir: '.', out: stdout, err: stderr);
}
