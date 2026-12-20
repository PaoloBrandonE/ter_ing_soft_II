import 'package:flutter_test/flutter_test.dart';
import '../tools/benchmark.dart' as benchmark;

void main() {
  test(
    'Mediana de once repeticiones para 1 000 y 10 000 movimientos',
    benchmark.main,
    tags: ['benchmark'],
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
