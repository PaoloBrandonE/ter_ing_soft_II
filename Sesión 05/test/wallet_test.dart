import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_unsaac/main.dart';
import 'package:wallet_unsaac/wallet.dart';
import 'package:wallet_unsaac/wallet_firestore.dart';

Movement sample(String id, {String? title, DateTime? date}) => Movement(
  id: id,
  title: title ?? id,
  category: 'Estudios',
  amount: 20,
  type: MovementType.expense,
  date: date ?? DateTime(2026, 11, 15),
);

void main() {
  test('Mapper convierte Timestamp, conserva ID y tolera datos ausentes', () {
    final m = sample('a');
    final map = MovementFirestoreMapper.toMap(m);
    expect(map['date'], isA<Timestamp>());
    expect(map.containsKey('id'), false);
    expect(MovementFirestoreMapper.fromMap(m.id, map).date, m.date);
    final empty = MovementFirestoreMapper.fromMap('b', {});
    expect(empty.id, 'b');
    expect(empty.amount, 0);
    expect(empty.title, '');
  });

  test('Mapper conserva datos de auditoría y borrado', () {
    final t = DateTime(2026, 11, 10);
    final m = Movement(
      id: 'a',
      title: 'Beca',
      category: 'Estudios',
      amount: 25,
      type: MovementType.income,
      date: t,
      deletedAt: t,
      createdAt: t,
      updatedAt: t,
      createdBy: 'a-uid',
    );
    final map = MovementFirestoreMapper.toMap(m);
    final copy = MovementFirestoreMapper.fromMap('a', map);
    expect(copy.createdAt, t);
    expect(copy.updatedAt, t);
    expect(copy.deletedAt, t);
    expect(copy.createdBy, 'a-uid');
  });

  test('El stream emite el estado inicial y el alta', () async {
    final repo = InMemoryWalletRepository();
    addTearDown(repo.close);
    final observed = repo.watchSummary().take(2).toList();
    await repo.addMovement(sample('a'));
    expect((await observed).map((s) => s.balance), [0, -20]);
  });

  test('El rango mensual incluye inicio, excluye fin y ordena', () async {
    final repo = InMemoryWalletRepository();
    addTearDown(repo.close);
    for (final item in [
      sample('previo', date: DateTime(2026, 10, 31, 23, 59, 59)),
      sample('inicio', date: DateTime(2026, 11)),
      sample('posterior', date: DateTime(2026, 11, 30, 23, 59, 59)),
      sample('fin', date: DateTime(2026, 12)),
    ]) {
      await repo.addMovement(item);
    }
    final result = await repo.watchMonth(DateTime(2026, 11, 15)).first;
    expect(result.active.map((m) => m.id), ['posterior', 'inicio']);
  });

  test('El borrado lógico conserva ID y permite restaurar', () async {
    final repo = InMemoryWalletRepository();
    addTearDown(repo.close);
    await repo.addMovement(sample('a'));
    await repo.softDelete('a');
    final deleted = await repo.loadSummary();
    expect(deleted.active, isEmpty);
    expect(deleted.trash.single.id, 'a');
    await repo.restore('a');
    final restored = await repo.loadSummary();
    expect(restored.trash, isEmpty);
    expect(restored.active.single.id, 'a');
  });

  testWidgets('StreamBuilder muestra el alta en el resumen', (tester) async {
    final repo = InMemoryWalletRepository();
    await tester.pumpWidget(WalletApp(repository: repo));
    await tester.pumpAndSettle();
    expect(find.text('Sin movimientos'), findsOneWidget);
    await repo.addMovement(sample('apunte', title: 'Apunte'));
    await tester.pumpAndSettle();
    expect(find.text('Apunte'), findsOneWidget);
    expect(find.text('Saldo S/ -20.00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.close();
  });
}
