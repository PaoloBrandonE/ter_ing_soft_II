import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:wallet_unsaac/main.dart' as wallet;

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 35));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Demostración E3: acceso, alta y panel', (tester) async {
    await wallet.main();
    await settle(tester);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'e3-${DateTime.now().microsecondsSinceEpoch}@example.test');
    await tester.enterText(fields.at(1), 'SoloDemo456');
    await tester.tap(find.text('Crear cuenta'));
    await settle(tester);
    expect(find.text('Sin movimientos'), findsOneWidget);
    await binding.takeScreenshot('s8-01-billetera');
    await tester.tap(find.text('Nuevo movimiento'));
    await settle(tester);
    final form = find.byType(TextFormField);
    await tester.enterText(form.at(0), 'Cuaderno');
    await tester.enterText(form.at(1), 'Estudios');
    await tester.enterText(form.at(2), '12.50');
    await tester.ensureVisible(find.text('Guardar'));
    await binding.takeScreenshot('s8-02-alta');
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(find.text('Cuaderno'), findsOneWidget);
    await tester.tap(find.text('Panel'));
    await settle(tester);
    expect(find.text('Saldo S/ -12.50'), findsOneWidget);
    expect(find.text('Egresos por categoría'), findsOneWidget);
    await binding.takeScreenshot('s8-03-panel');
  });
}