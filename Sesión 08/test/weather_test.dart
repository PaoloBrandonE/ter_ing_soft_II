import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wallet_unsaac/weather.dart';

const sample =
    '{"current":{"temperature_2m":17.5,"weather_code":2,"time":"2026-11-30T12:00"}}';

void main() {
  test('Clima de Cusco con reintento tras HTTP 500', () async {
    var calls = 0;
    final client = MockClient((r) async {
      expect(r.url.queryParameters['latitude'], '-13.52');
      return ++calls == 1 ? http.Response('', 500) : http.Response(sample, 200);
    });
    final w = await HttpRepository(
      client,
      weatherUri(),
      Weather.fromJson,
    ).load();
    expect(w.temperature, 17.5);
    expect(w.description, 'Nubes');
    expect(calls, 2);
  });
  test('Bearer, 401/403, 404, JSON inválido y timeout', () async {
    for (final (status, error) in [
      (401, WeatherFailure.credentials),
      (403, WeatherFailure.credentials),
      (404, WeatherFailure.notFound),
      (200, WeatherFailure.invalid),
    ]) {
      final client = MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer muestra');
        return http.Response('inválido', status);
      });
      await expectLater(
        HttpRepository(
          client,
          weatherUri(),
          Weather.fromJson,
          token: 'muestra',
        ).load(),
        throwsA(error),
      );
    }
    final slow = MockClient((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return http.Response(sample, 200);
    });
    await expectLater(
      HttpRepository(
        slow,
        weatherUri(),
        Weather.fromJson,
        timeout: const Duration(milliseconds: 3),
      ).load(),
      throwsA(WeatherFailure.timeout),
    );
  });
  test('Calidad del aire a partir del AQI', () async {
    final client = MockClient(
      (_) async => http.Response('{"current":{"us_aqi":24}}', 200),
    );
    expect(
      (await HttpRepository(client, airUri(), AirQuality.fromJson).load()).aqi,
      24,
    );
  });
  testWidgets('Sin servidor se conserva el dato con aviso y reintento', (
    tester,
  ) async {
    var failing = false;
    final client = MockClient((_) async {
      if (failing) throw http.ClientException('sin red');
      return http.Response(sample, 200);
    });
    final bloc = WeatherBloc(
      HttpRepository(client, weatherUri(), Weather.fromJson),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(
            value: bloc,
            child: WeatherCard<Weather>(
              title: 'Clima',
              describe: (w) => '${w.temperature} °C',
            ),
          ),
        ),
      ),
    );
    bloc.add(WeatherEvent.requested);
    await tester.pumpAndSettle();
    expect(find.text('17.5 °C'), findsOneWidget);
    failing = true;
    bloc.add(WeatherEvent.retryRequested);
    await tester.pumpAndSettle();
    expect(find.text('Desactualizado'), findsOneWidget);
    expect(find.text('17.5 °C'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(bloc.close);
  });
}
