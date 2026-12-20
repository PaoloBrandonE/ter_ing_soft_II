import '../test/dashboard_test.dart' as dashboard;
import '../test/desktop_flow_test.dart' as integration_host;
import '../test/quality_test.dart' as quality;
import '../test/wallet_test.dart' as wallet;
import '../test/weather_test.dart' as weather;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Panel', dashboard.main);
  group('Recorrido', integration_host.main);
  group('Mocktail y BLoC', quality.main);
  group('Billetera', wallet.main);
  group('Clima', weather.main);
}
