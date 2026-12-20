import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;

const weatherBase = String.fromEnvironment(
  'WEATHER_BASE_URL',
  defaultValue: 'https://api.open-meteo.com/v1/forecast',
);
const serviceToken = String.fromEnvironment('WEATHER_API_TOKEN');
const serviceUrl = String.fromEnvironment(
  'WEATHER_AUTH_URL',
  defaultValue: 'https://api.github.com/user',
);
typedef Json = Map<String, dynamic>;

enum WeatherFailure {
  network,
  timeout,
  credentials,
  notFound,
  server,
  invalid;

  bool get transient => this == network || this == timeout || this == server;
  String get message => switch (this) {
    network => 'Servicio sin conexión.',
    timeout => 'Se agotó el tiempo de espera.',
    credentials => 'Credencial inválida o acceso denegado.',
    notFound => 'Servicio no encontrado.',
    server => 'Error en el servicio.',
    invalid => 'Respuesta inválida.',
  };
}

class Weather {
  const Weather(this.temperature, this.code, this.time);
  final double temperature;
  final int code;
  final DateTime time;
  String get description => switch (code) {
    0 => 'Despejado',
    1 || 2 || 3 => 'Nubes',
    45 || 48 => 'Niebla',
    >= 51 && <= 67 => 'Lluvia',
    >= 71 && <= 77 => 'Nieve',
    >= 80 && <= 82 => 'Chubascos',
    >= 95 => 'Tormenta',
    _ => 'Código $code',
  };
  static Weather fromJson(Json json) {
    final current = json['current'] as Map;
    return Weather(
      (current['temperature_2m'] as num).toDouble(),
      (current['weather_code'] as num).toInt(),
      DateTime.parse(current['time'] as String),
    );
  }
}

class AirQuality {
  const AirQuality(this.aqi);
  final int aqi;
  static AirQuality fromJson(Json json) =>
      AirQuality(((json['current'] as Map)['us_aqi'] as num).round());
}

abstract interface class RemoteRepository<T> {
  Future<T> load();
}

Uri weatherUri() => Uri.parse(weatherBase).replace(
  queryParameters: {
    'latitude': '-13.52',
    'longitude': '-71.97',
    'current': 'temperature_2m,weather_code',
    'timezone': 'America/Lima',
  },
);
Uri airUri() => Uri.https('air-quality-api.open-meteo.com', '/v1/air-quality', {
  'latitude': '-13.52',
  'longitude': '-71.97',
  'current': 'us_aqi',
});

class HttpRepository<T> implements RemoteRepository<T> {
  HttpRepository(
    this.client,
    this.uri,
    this.decode, {
    this.timeout = const Duration(seconds: 5),
    this.token = '',
  });
  final http.Client client;
  final Uri uri;
  final T Function(Json) decode;
  final Duration timeout;
  final String token;

  @override
  Future<T> load() async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _read();
      } on WeatherFailure catch (e) {
        if (attempt > 0 || !e.transient) rethrow;
      }
    }
  }

  Future<T> _read() async {
    try {
      final res = await client
          .get(
            uri,
            headers: {
              'Accept': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
          )
          .timeout(timeout);
      if (res.statusCode == 401 || res.statusCode == 403)
        throw WeatherFailure.credentials;
      if (res.statusCode == 404) throw WeatherFailure.notFound;
      if (res.statusCode >= 500 || res.statusCode == 429) {
        throw WeatherFailure.server;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw WeatherFailure.invalid;
      }
      try {
        return decode(jsonDecode(utf8.decode(res.bodyBytes)) as Json);
      } on Object {
        throw WeatherFailure.invalid;
      }
    } on TimeoutException {
      throw WeatherFailure.timeout;
    } on http.ClientException {
      throw WeatherFailure.network;
    }
  }
}

class WeatherState<T> {
  const WeatherState({this.value, this.failure, this.loading = false});
  final T? value;
  final WeatherFailure? failure;
  final bool loading;
}

enum WeatherEvent { requested, retryRequested }

class WeatherBloc<T> extends Bloc<WeatherEvent, WeatherState<T>> {
  WeatherBloc(this.repository) : super(WeatherState<T>(loading: true)) {
    on<WeatherEvent>(_load);
  }
  final RemoteRepository<T> repository;
  T? _cached;
  bool _requesting = false;
  Future<void> _load(WeatherEvent _, Emitter<WeatherState<T>> emit) async {
    if (_requesting) return;
    _requesting = true;
    emit(WeatherState<T>(loading: true, value: _cached));
    try {
      _cached = await repository.load();
      emit(WeatherState<T>(value: _cached));
    } on WeatherFailure catch (error) {
      emit(WeatherState<T>(value: _cached, failure: error));
    } finally {
      _requesting = false;
    }
  }
}

class WeatherCard<T> extends StatelessWidget {
  const WeatherCard({super.key, required this.title, required this.describe});
  final String title;
  final String Function(T) describe;
  @override
  Widget build(BuildContext context) =>
      BlocBuilder<WeatherBloc<T>, WeatherState<T>>(
        builder: (context, state) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                if (state.loading) const LinearProgressIndicator(),
                if (state.value case final T value) Text(describe(value)),
                if (state.failure != null) ...[
                  if (state.value != null) const Text('Desactualizado'),
                  Text(state.failure!.message),
                  TextButton(
                    onPressed: () => context.read<WeatherBloc<T>>().add(
                      WeatherEvent.retryRequested,
                    ),
                    child: const Text('Reintentar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}

class RemotePanel extends StatefulWidget {
  const RemotePanel({super.key});
  @override
  State<RemotePanel> createState() => _RemotePanelState();
}

class _RemotePanelState extends State<RemotePanel> {
  final client = http.Client();
  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(
        create: (_) =>
            WeatherBloc(HttpRepository(client, weatherUri(), Weather.fromJson))
              ..add(WeatherEvent.requested),
      ),
      BlocProvider(
        create: (_) =>
            WeatherBloc(HttpRepository(client, airUri(), AirQuality.fromJson))
              ..add(WeatherEvent.requested),
      ),
      if (serviceToken.isNotEmpty)
        BlocProvider(
          create: (_) => WeatherBloc(
            HttpRepository(
              client,
              Uri.parse(serviceUrl),
              (m) => m['login'] as String,
              token: serviceToken,
            ),
          )..add(WeatherEvent.requested),
        ),
    ],
    child: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        WeatherCard<Weather>(
          title: 'Clima de Cusco',
          describe: (w) =>
              '${w.temperature.toStringAsFixed(1)} °C · ${w.description}',
        ),
        WeatherCard<AirQuality>(
          title: 'Calidad del aire',
          describe: (a) => 'Índice AQI ${a.aqi}',
        ),
        if (serviceToken.isNotEmpty)
          WeatherCard<String>(
            title: 'Servicio autenticado',
            describe: (s) => s,
          ),
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Open-Meteo y CAMS · CC BY 4.0'),
        ),
      ],
    ),
  );
}
