import 'package:blood_spike_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows what Blood returned', (tester) async {
    await tester.pumpWidget(SpikeApp(calls: callBlood()));
    expect(find.text('42'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Hello, Ɛtɔnam!'), findsOneWidget);
    expect(find.textContaining('integer_overflow'), findsOneWidget);
  });

  testWidgets('the button runs the benchmark', (tester) async {
    await tester.pumpWidget(SpikeApp(calls: callBlood()));
    await tester.tap(find.text('Sum 10 million numbers'));
    await tester.pump();
    expect(find.text('Summing'), findsOneWidget);
    final result = find.textContaining('Blood: ');
    for (var i = 0; i < 100 && result.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    expect(result, findsOneWidget);
    expect(find.text('Sum 10 million numbers'), findsOneWidget);
  });
}
