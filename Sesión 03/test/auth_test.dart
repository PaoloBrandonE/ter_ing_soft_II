import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_unsaac/auth.dart';
import 'package:wallet_unsaac/session_app.dart';
import 'package:wallet_unsaac/wallet.dart';

class FailingReset extends LocalAuth {
  @override
  Future<void> reset(String email) async => throw AuthFailure.network;
}

void main() {
  test('Registro, nombre conservando UID, cierre y acceso', () async {
    final repo = LocalAuth();
    final bloc = AuthBloc(repo);
    await bloc.stream.firstWhere((s) => s.phase == SessionPhase.guest);
    Future<AuthState> send(
      AuthRequested event,
      bool Function(AuthState) match,
    ) {
      final result = bloc.stream.firstWhere(match);
      bloc.add(event);
      return result.timeout(const Duration(seconds: 3));
    }

    const email = 'persona@example.com';
    final created = await send(
      AuthRequested(AuthAction.register, email: email, value: 'clave123'),
      (s) => s.phase == SessionPhase.authenticated,
    );
    final renamed = await send(
      AuthRequested(AuthAction.rename, value: 'Ana'),
      (s) => s.user?.displayName == 'Ana',
    );
    expect(renamed.user!.uid, created.user!.uid);
    final resetName = await send(
      AuthRequested(AuthAction.rename, value: '  '),
      (s) => !s.busy && s.user?.displayName == null,
    );
    expect(resetName.user!.name, email);
    await send(
      AuthRequested(AuthAction.logout),
      (s) => s.phase == SessionPhase.guest,
    );
    await send(
      AuthRequested(AuthAction.login, email: email, value: 'clave123'),
      (s) => s.phase == SessionPhase.authenticated,
    );
    await bloc.close();
    await repo.close();
  });

  test('Recuperación genérica y error de red', () async {
    for (final repo in [LocalAuth(), FailingReset()]) {
      final bloc = AuthBloc(repo);
      await bloc.stream.firstWhere((s) => s.phase == SessionPhase.guest);
      final message = bloc.stream.firstWhere((s) => s.message != null);
      bloc.add(AuthRequested(AuthAction.reset, email: 'persona@example.com'));
      expect(
        (await message).message,
        repo is FailingReset
            ? 'No hay conexión. Intenta otra vez.'
            : 'Si el correo está registrado, recibirás un enlace.',
      );
      await bloc.close();
      await repo.close();
    }
  });

  test('La expiración emite el mensaje de sesión no voluntaria', () async {
    final repo = LocalAuth();
    final bloc = AuthBloc(repo);
    await bloc.stream.firstWhere((state) => state.phase == SessionPhase.guest);
    var state = bloc.stream.firstWhere((state) => state.user != null);
    await repo.register('persona@example.com', 'clave123');
    await state;
    state = bloc.stream.firstWhere((state) => state.message != null);
    repo.expire();
    expect((await state).message, 'La sesión expiró.');
    await bloc.close();
    await repo.close();
  });

  testWidgets('Registro inválido y expiración visible', (tester) async {
    final repo = LocalAuth();
    await tester.pumpWidget(
      SessionApp(auth: repo, wallet: InMemoryWalletRepository.new),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cuenta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    expect(find.text('Ingresa un correo válido.'), findsOneWidget);
    await repo.register('persona@example.com', 'clave123');
    await tester.pumpAndSettle();
    expect(find.text('Saldo S/ 0.00'), findsOneWidget);
    repo.expire();
    await tester.pumpAndSettle();
    expect(find.text('Volver a iniciar sesión'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.close();
  });
}
