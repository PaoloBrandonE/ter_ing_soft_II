import 'dart:isolate';
import '../lib/dashboard_data.dart';
import '../lib/wallet.dart';

List<Movement> samples(int size) => List.generate(
  size,
  (i) => Movement(
    id: 'm$i',
    title: 'Movimiento $i',
    category: 'Categoría ${i % 12}',
    amount: ((i % 93) + 1).toDouble(),
    type: i % 3 == 0 ? MovementType.income : MovementType.expense,
    date: DateTime(2026, 1, i % 360 + 1),
  ),
);

DashboardData calculate(List<Movement> rows) => DashboardCalculator.build(
  rows,
  DashboardFilter(Period.all, DateTime(2026, 12)),
);

double median(List<int> values) {
  values.sort();
  return values[values.length ~/ 2] / 1000;
}

Future<void> main() async {
  for (final size in [1000, 10000]) {
    final input = samples(size);
    for (var i = 0; i < 4; i++) {
      calculate(input);
    }
    final local = <int>[], remote = <int>[];
    for (var i = 0; i < 11; i++) {
      final direct = Stopwatch()..start();
      final result = calculate(input);
      local.add(direct.elapsedMicroseconds);
      final isolate = Stopwatch()..start();
      final other = await Isolate.run(() => calculate(input));
      remote.add(isolate.elapsedMicroseconds);
      if (result.count != size || result.balance != other.balance)
        throw StateError('Resultado inconsistente');
    }
    print(
      '$size movimientos | directo ${median(local).toStringAsFixed(3)} ms | isolate ${median(remote).toStringAsFixed(3)} ms',
    );
  }
}
