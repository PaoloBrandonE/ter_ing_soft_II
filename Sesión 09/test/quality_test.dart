import 'dart:async';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:wallet_unsaac/auth.dart';
import 'package:wallet_unsaac/dashboard_data.dart';
import 'package:wallet_unsaac/wallet.dart';
import 'package:wallet_unsaac/weather.dart';

class MockAuth extends Mock implements AuthRepository {}

class MockWeather extends Mock implements RemoteRepository<Weather> {}

void main() {
  late MockAuth auth;
  late StreamController<AuthUser?> sessions;
  setUp(() {
    auth = MockAuth();
    sessions = StreamController<AuthUser?>.broadcast();
    when(auth.watch).thenAnswer((_) => sessions.stream);
  });
  tearDown(() async => sessions.close());

  blocTest<AuthBloc, AuthState>(
    'AuthBloc restaura usuario y registra expiración',
    build: () => AuthBloc(auth),
    act: (bloc) async {
      sessions.add(const AuthUser('a', 'persona@example.com'));
      await Future<void>.delayed(Duration.zero);
      sessions.add(null);
    },
    expect: () => [
      isA<AuthState>().having((s) => s.user?.uid, 'uid', 'a'),
      isA<AuthState>().having((s) => s.message, 'mensaje', 'La sesión expiró.'),
    ],
  );

  blocTest<WeatherBloc<Weather>, WeatherState<Weather>>(
    'WeatherBloc expone tiempo de espera',
    build: () {
      final weather = MockWeather();
      when(weather.load).thenThrow(WeatherFailure.timeout);
      return WeatherBloc(weather);
    },
    act: (bloc) => bloc.add(WeatherEvent.requested),
    expect: () => [
      isA<WeatherState<Weather>>().having((s) => s.loading, 'carga', true),
      isA<WeatherState<Weather>>().having(
        (s) => s.failure,
        'causa',
        WeatherFailure.timeout,
      ),
    ],
  );

  test('Cero movimientos y cambio de año con egreso anterior', () {
    final date = DateTime(2026, 1);
    final filter = DashboardFilter(Period.month, date);
    expect(DashboardCalculator.build([], filter).change, isNull);
    Movement movement(String id, DateTime at, double amount) => Movement(
      id: id,
      title: id,
      category: 'Estudios',
      amount: amount,
      type: MovementType.expense,
      date: at,
    );
    final result = DashboardCalculator.build([
      movement('saldo previo', DateTime(2025, 12, 31), 100),
      movement('egreso actual', date, 25),
    ], filter);
    expect(result.expense, 25);
    expect(result.change, -75);
  });
}
