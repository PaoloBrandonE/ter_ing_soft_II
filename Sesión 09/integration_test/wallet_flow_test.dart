import 'package:integration_test/integration_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wallet_unsaac/main.dart';
import 'package:wallet_unsaac/wallet.dart';
import 'package:wallet_unsaac/auth.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Alta de egreso y comprobación del panel', (tester) async {
    final repo = InMemoryWalletRepository();
    final auth = LocalAuth();
    await tester.pumpWidget(WalletApp(repository: repo, auth: auth));
    await tester.pumpAndSettle();
    expect(find.text('Iniciar sesión'), findsOneWidget);
    await auth.register('persona@example.com', 'clave123');
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo movimiento'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Cuaderno');
    await tester.enterText(fields.at(1), 'Estudios');
    await tester.enterText(fields.at(2), '12.50');
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Cuaderno'), findsOneWidget);
    await tester.tap(find.text('Panel'));
    await tester.pumpAndSettle();
    expect(find.text('Saldo S/ -12.50'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await repo.close();
    await auth.close();
  });
}
