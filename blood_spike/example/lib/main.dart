import 'dart:isolate';

import 'package:blood_spike/blood_spike.dart' as blood;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'benchmark.dart';

const _surface = Color(0xFF2B1013);
const _text = Color(0xFFF6E3E0);
const _quiet = Color(0xFFCFA39E);

/// Each call as the developer would write it, with what it returned.
List<(String, String)> callBlood() => [
  ('add(2, 40)', '${blood.add(2, 40)}'),
  ('sum([1, -2, 4])', '${blood.sum(Int64List.fromList([1, -2, 4]))}'),
  ("greet('Ɛtɔnam')", blood.greet('Ɛtɔnam')),
  ('add(9223372036854775807, 1)', _trap()),
];

String _trap() {
  try {
    return '${blood.add(0x7fffffffffffffff, 1)}';
  } on blood.BloodTrap catch (trap) {
    return '$trap';
  }
}

Future<void> main() async {
  final calls = callBlood();
  for (final (call, result) in calls) {
    debugPrint('BLOOD $call = $result');
  }
  runApp(SpikeApp(calls: calls));
  if (const bool.fromEnvironment('BENCH')) {
    final result = await Isolate.run(benchmark);
    debugPrint('BENCH ${kReleaseMode ? 'release' : 'NOT release'}\n$result');
  }
}

class SpikeApp extends StatelessWidget {
  const SpikeApp({required this.calls, super.key});

  final List<(String, String)> calls;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Blood in Flutter',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      scaffoldBackgroundColor: _surface,
      colorScheme: const ColorScheme.dark(
        surface: _surface,
        onSurface: _text,
        primary: _text,
        onPrimary: _surface,
      ),
    ),
    home: Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            const Text(
              'Dart called Blood',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 32),
            for (final (call, result) in calls) ...[
              Text(call, style: const TextStyle(fontSize: 15, color: _quiet)),
              const SizedBox(height: 4),
              Text(result, style: const TextStyle(fontSize: 22)),
              const SizedBox(height: 24),
            ],
            const _Benchmark(),
          ],
        ),
      ),
    ),
  );
}

class _Benchmark extends StatefulWidget {
  const _Benchmark();

  @override
  State<_Benchmark> createState() => _BenchmarkState();
}

class _BenchmarkState extends State<_Benchmark> {
  Future<String>? _result;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _result,
    builder: (context, snapshot) {
      final running = snapshot.connectionState == ConnectionState.waiting;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: running
                ? null
                : () => setState(() {
                    _result = Isolate.run(benchmark);
                  }),
            child: Text(running ? 'Summing' : 'Sum 10 million numbers'),
          ),
          if (snapshot.hasData || snapshot.hasError) ...[
            const SizedBox(height: 16),
            Text(
              '${snapshot.data ?? snapshot.error}'
              '${kReleaseMode ? '' : '\nOnly a release build gives fair times.'}',
              style: const TextStyle(fontSize: 17, height: 1.5),
            ),
          ],
        ],
      );
    },
  );
}
