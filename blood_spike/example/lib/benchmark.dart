import 'dart:typed_data';

import 'package:blood_spike/blood_spike.dart' as blood;

const _length = 10000000;
const _runs = 10;

int _dartSum(Int64List xs) {
  var total = 0;
  for (var i = 0; i < xs.length; i++) {
    total += xs[i];
  }
  return total;
}

/// Sums the same 10 million numbers with Blood and with Dart, 10 times each.
String benchmark() {
  final xs = Int64List(_length);
  for (var i = 0; i < _length; i++) {
    xs[i] = (i * 7919) % 1000 - 500;
  }
  final expected = _dartSum(xs);
  final times = {blood.sum: <int>[], _dartSum: <int>[]};
  // The first 3 rounds only warm up. Taking turns spreads any slow moment.
  for (var round = -3; round < _runs; round++) {
    for (final MapEntry(key: sum, value: taken) in times.entries) {
      final watch = Stopwatch()..start();
      final total = sum(xs);
      watch.stop();
      if (total != expected) throw StateError('$total is not $expected');
      if (round >= 0) taken.add(watch.elapsedMicroseconds);
    }
  }
  return 'Blood: ${_summary(times[blood.sum]!)}\n'
      'Dart: ${_summary(times[_dartSum]!)}';
}

String _summary(List<int> micros) {
  final sorted = [...micros]..sort();
  String ms(num value) => (value / 1000).toStringAsFixed(2);
  final median = (sorted[_runs ~/ 2 - 1] + sorted[_runs ~/ 2]) / 2;
  return '${ms(median)} ms median, ${ms(sorted.first)} to ${ms(sorted.last)}';
}
