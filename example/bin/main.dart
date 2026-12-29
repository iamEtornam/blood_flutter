import 'package:blood_flutter/blood_flutter.dart';
import 'package:blood_flutter_example/src/blood/api.g.dart';

Future<void> main() async {
  if (!isBloodSupported) {
    print('Blood code only runs on arm64 macOS, iOS and Android.');
    return;
  }

  final ama = admit(const Person(name: 'Ama', age: 30, email: null));
  print('Admitted ${ama.name}');

  // The same call in another isolate, so the UI stays smooth.
  final esi = await admitAsync(
    const Person(name: 'Esi', age: 41, email: 'esi@example.com'),
  );
  print('Admitted ${esi.name}');

  try {
    admit(const Person(name: 'Kofi', age: 12, email: null));
  } on TooYoung catch (e) {
    print('Too young: ${e.age}');
  }
}
