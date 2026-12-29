import 'dart:io';

/// The one Blood version this release works with.
const supportedBloodVersion = '0.0.25';

/// The oldest Android API level Blood supports: Android 9.
const minAndroidSdk = 28;

/// A problem the developer has to fix, with a message meant for them.
class BloodToolError implements Exception {
  BloodToolError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The installed Blood compiler.
class BloodCompiler {
  BloodCompiler._(this._path);

  final String _path;

  /// Looks at [configuredPath], then `~/.blood`, then `PATH`.
  static Future<BloodCompiler> find({
    String? configuredPath,
    Map<String, String>? environment,
  }) async {
    if (configuredPath != null) {
      if (File(configuredPath).existsSync()) {
        return BloodCompiler._(configuredPath);
      }
      throw BloodToolError('There is no Blood compiler at $configuredPath.');
    }
    final env = environment ?? Platform.environment;
    final candidates = [
      if (env['HOME'] case final home?) '$home/.blood/bin/blood',
      for (final dir in (env['PATH'] ?? '').split(':'))
        if (dir.isNotEmpty) '$dir/blood',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return BloodCompiler._(path);
    }
    throw BloodToolError(
      'Blood is not installed. This version of blood_flutter needs Blood '
      '$supportedBloodVersion: see https://blood-lang.org.',
    );
  }

  /// Runs a Blood command and returns what it printed.
  Future<String> run(
    List<String> args, {
    required String cwd,
    Map<String, String> environment = const {},
  }) => runTool(
    _path,
    args,
    cwd: cwd,
    // The variable beats the version in workspace.blood, so set it here in
    // case the developer's shell asks for another one.
    environment: {...environment, 'BLOOD_TOOLCHAIN': supportedBloodVersion},
  );
}

/// Runs a program and returns its output, or throws with everything it said.
Future<String> runTool(
  String program,
  List<String> args, {
  String? cwd,
  Map<String, String>? environment,
}) async {
  final ProcessResult result;
  try {
    result = await Process.run(
      program,
      args,
      workingDirectory: cwd,
      environment: environment,
    );
  } on ProcessException catch (e) {
    throw BloodToolError('Could not run $program: ${e.message}');
  }
  if (result.exitCode != 0) {
    throw BloodToolError(
      '$program ${args.join(' ')} failed:\n${result.stderr}${result.stdout}',
    );
  }
  return result.stdout as String;
}
