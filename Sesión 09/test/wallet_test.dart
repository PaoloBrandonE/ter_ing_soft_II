import 'dart:async';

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

class DelayedRepository extends InMemoryWalletRepository {
  final pending = Completer<void>();
  @override
  Future<void> updateMovement(Movement value) => pending.future;
}

class FailedReadRepository extends InMemoryWalletRepository {
  bool fail = true;
  @override
  Stream<WalletSummary> watchSummary() => fail
      ? Stream.error(StateError('lectura de prueba'))
      : super.watchSummary();
}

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

  if (session == 6) {
    test('BLoC crea, edita, archiva y restaura por el stream', () async {
      final repo = InMemoryWalletRepository();
      final bloc = MovementsBloc(repo);
      addTearDown(() async {
        await bloc.close();
        await repo.close();
      });
      Future<void> check(
        MovementsEvent event,
        bool Function(WalletSummary) condition,
      ) async {
        final received = bloc.stream.firstWhere(
          (s) => s.phase == Phase.ready && !s.syncing && condition(s.summary),
        );
        bloc.add(event);
        await received.timeout(const Duration(seconds: 2));
      }

      await check(MovementsStarted(), (s) => s.active.isEmpty);
      await check(MovementAdded(sample('a')), (s) => s.active.length == 1);
      await check(
        MovementUpdated(sample('a', title: 'Editado')),
        (s) => s.active.any((m) => m.title == 'Editado'),
      );
      await check(MovementRemoved('a'), (s) => s.trash.any((m) => m.id == 'a'));
      await check(
        MovementRestored('a'),
        (s) => s.active.any((m) => m.id == 'a'),
      );
    });

    test(
      'BLoC revierte la edición optimista tras un error de escritura',
      () async {
        final repo = DelayedRepository();
        await repo.addMovement(sample('a', title: 'Original'));
        final bloc = MovementsBloc(repo);
        addTearDown(() async {
          await bloc.close();
          await repo.close();
        });
        final ready = bloc.stream.firstWhere((s) => s.phase == Phase.ready);
        bloc.add(MovementsStarted());
        await ready;
        final pending = bloc.stream.firstWhere((s) => s.syncing);
        bloc.add(MovementUpdated(sample('a', title: 'Editado')));
        expect((await pending).summary.active.single.title, 'Editado');
        final failed = bloc.stream.firstWhere((s) => s.phase == Phase.failure);
        repo.pending.completeError(StateError('rechazado'));
        final result = await failed;
        expect(result.summary.active.single.title, 'Original');
        expect(result.syncing, false);
      },
    );

    test('BLoC permite reintentar una lectura fallida', () async {
      final repo = FailedReadRepository();
      final bloc = MovementsBloc(repo);
      addTearDown(() async {
        await bloc.close();
        await repo.close();
      });
      final failed = bloc.stream.firstWhere((s) => s.phase == Phase.failure);
      bloc.add(MovementsStarted());
      await failed;
      repo.fail = false;
      final ready = bloc.stream.firstWhere((s) => s.phase == Phase.ready);
      bloc.add(MovementsStarted());
      expect((await ready).summary.active, isEmpty);
    });

    testWidgets('Estado vacío, formulario inválido y alta visible', (
      tester,
    ) async {
      final repo = InMemoryWalletRepository();
      await tester.pumpWidget(WalletApp(repository: repo));
      await tester.pumpAndSettle();
      expect(find.text('Sin movimientos'), findsOneWidget);
      await tester.tap(find.text('Nuevo movimiento'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Ingresa de 1 a 120 caracteres'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).at(0), 'Cuaderno');
      await tester.enterText(find.byType(TextFormField).at(1), 'Estudios');
      for (final amount in ['0', '-12', '12,50']) {
        await tester.enterText(find.byType(TextFormField).at(2), amount);
        await tester.tap(find.text('Guardar'));
        await tester.pumpAndSettle();
        if (amount != '12,50')
          expect(find.text('Ingresa un monto mayor que cero'), findsOneWidget);
      }
      expect(find.text('Cuaderno'), findsOneWidget);
      expect(find.text('Saldo S/ -12.50'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await repo.close();
    });

    testWidgets('Búsqueda por categoría, filtro por tipo y papelera', (
      tester,
    ) async {
      final repo = InMemoryWalletRepository();
      await repo.addMovement(sample('cuaderno', title: 'Cuaderno'));
      await tester.pumpWidget(WalletApp(repository: repo));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'estudios');
      expect(find.text('Cuaderno'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ingreso'));
      await tester.pumpAndSettle();
      expect(find.text('Sin coincidencias'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ingreso'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Eliminar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(find.text('Cuaderno'), findsOneWidget);
      await tester.tap(find.byTooltip('Eliminar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
      await tester.pumpAndSettle();
      expect(find.text('Sin movimientos'), findsOneWidget);
      await tester.tap(find.text('Papelera'));
      await tester.pumpAndSettle();
      expect(find.text('Cuaderno'), findsOneWidget);
      await tester.tap(find.text('Restaurar'));
      await tester.pumpAndSettle();
      expect(find.text('Papelera vacía'), findsOneWidget);
      expect((await repo.loadSummary()).active.single.id, 'cuaderno');
      await tester.pumpWidget(const SizedBox.shrink());
      await repo.close();
    });
  }
}
