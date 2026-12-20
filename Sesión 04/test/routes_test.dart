import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_unsaac/auth.dart';
import 'package:wallet_unsaac/session_app.dart';
import 'package:wallet_unsaac/wallet.dart';

void main() {
  test('Matriz del guardián en carga, invitado y autenticado', () {
    expect(
      redirectSession(
        const AuthState(SessionPhase.checking),
        Uri.parse('/profile'),
      ),
      '/splash?from=%2Fprofile',
    );
    expect(
      redirectSession(
        const AuthState(SessionPhase.guest),
        Uri.parse('/profile'),
      ),
      '/login?from=%2Fprofile',
    );
    expect(
      redirectSession(
        const AuthState(SessionPhase.authenticated),
        Uri.parse('/login?from=%2Fmovement%2Ftx-001'),
      ),
      '/movement/tx-001',
    );
    expect(
      redirectSession(
        const AuthState(SessionPhase.authenticated),
        Uri.parse('/login?from=https%3A%2F%2Fexample.com'),
      ),
      '/home',
    );
  });

  testWidgets('El enlace profundo conserva destino tras autenticación', (
    tester,
  ) async {
    final auth = LocalAuth();
    final wallet = InMemoryWalletRepository();
    await wallet.addMovement(
      Movement(
        id: 'tx-001',
        title: 'Cuaderno',
        category: 'Estudios',
        amount: 12.5,
        type: MovementType.expense,
        date: DateTime(2026, 1, 1),
      ),
    );
    await tester.pumpWidget(
      SessionApp(auth: auth, wallet: () => wallet, initial: '/movement/tx-001'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await auth.register('persona@example.com', 'clave123');
    await tester.pumpAndSettle();
    expect(find.text('Cuaderno · S/ 12.50'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.close();
    await wallet.close();
  });

  testWidgets('Sesión expirada desde perfil y navegación de ajustes', (
    tester,
  ) async {
    final auth = LocalAuth();
    await auth.register('persona@example.com', 'clave123');
    await tester.pumpWidget(
      SessionApp(
        auth: auth,
        wallet: InMemoryWalletRepository.new,
        initial: '/profile',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cerrar sesión'), findsOneWidget);
    await tester.tap(find.text('Ajustes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacidad'));
    await tester.pumpAndSettle();
    expect(find.text('Ajustes: privacidad'), findsOneWidget);
    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    auth.expire();
    await tester.pumpAndSettle();
    expect(find.text('La sesión expiró.'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.close();
  });

  testWidgets('Ajuste desconocido muestra error', (tester) async {
    final auth = LocalAuth();
    await auth.register('persona@example.com', 'clave123');
    await tester.pumpWidget(
      SessionApp(
        auth: auth,
        wallet: InMemoryWalletRepository.new,
        initial: '/settings/indefinido',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Página o movimiento no encontrado'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.close();
  });
  testWidgets('Cierre voluntario redirige al acceso con un mensaje distinto', (
    tester,
  ) async {
    final auth = LocalAuth();
    await auth.register('persona@example.com', 'clave123');
    await tester.pumpWidget(
      SessionApp(
        auth: auth,
        wallet: InMemoryWalletRepository.new,
        initial: '/profile',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Se cerró la sesión.'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await auth.close();
  });
}
