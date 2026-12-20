import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_unsaac/dashboard.dart';
import 'package:wallet_unsaac/dashboard_data.dart';
import 'package:wallet_unsaac/wallet.dart';

Movement movement(
  String id,
  int month,
  int day,
  double amount, {
  bool income = false,
  String category = 'Estudios',
  bool deleted = false,
}) => Movement(
  id: id,
  title: id,
  category: category,
  amount: amount,
  date: DateTime(2026, month, day),
  type: income ? MovementType.income : MovementType.expense,
  deletedAt: deleted ? DateTime(2026, 12, 1) : null,
);

void main() {
  test('Agrupación, filtro, saldo diario y variación mensual', () {
    final items = [
      movement('a', 10, 21, 20),
      movement('b', 11, 8, 30, category: 'Movilidad'),
      movement('c', 11, 1, 100, income: true),
      movement('d', 11, 2, 14, deleted: true),
    ];
    final data = DashboardCalculator.build(
      items,
      DashboardFilter(Period.month, DateTime(2026, 11)),
    );
    expect(data.income, 100);
    expect(data.expense, 30);
    expect(data.balance, 70);
    expect(data.count, 2);
    expect(data.categories.single.category, 'Movilidad');
    expect(data.balanceHistory.map((e) => e.balance), [100, 70]);
    expect(data.change, 50);
    expect(data.months.single.month, DateTime(2026, 11));
  });

  test('Mes anterior en cero y formato CSV', () {
    final data = DashboardCalculator.build([
      movement('a', 11, 2, 5.2, category: 'A "B"'),
    ], DashboardFilter(Period.all, DateTime(2026, 11)));
    expect(data.change, isNull);
    expect(data.csv(), 'categoria,total\n"A ""B""",5.20');
  });

  testWidgets('Panel presenta vacío y después indicadores y gráficos', (
    tester,
  ) async {
    final repo = InMemoryWalletRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DashboardPage(repository: repo)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sin movimientos para el filtro'), findsOneWidget);
    await repo.addMovement(movement('a', 11, 2, 5));
    await tester.pumpAndSettle();
    expect(find.text('Saldo S/ -5.00'), findsOneWidget);
    expect(find.text('Egresos por categoría'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.close();
  });
}
