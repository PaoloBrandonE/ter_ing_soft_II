import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:wallet_unsaac/weather.dart';

void main() {
  test(
    'Servicio HTTP con Bearer acepta lectura y distingue HTTP 401 y 403',
    () async {
      final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final statuses = <int>[];
      listener.listen((request) async {
        final authorization = request.headers.value(
          HttpHeaders.authorizationHeader,
        );
        final status = switch (authorization) {
          'Bearer test-read' => HttpStatus.ok,
          'Bearer test-restricted' => HttpStatus.forbidden,
          _ => HttpStatus.unauthorized,
        };
        statuses.add(status);
        request.response.statusCode = status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'login': 'wallet-prueba'}));
        await request.response.close();
      });
      final client = http.Client();
      addTearDown(() async {
        client.close();
        await listener.close(force: true);
      });
      final endpoint = Uri.parse('http://127.0.0.1:${listener.port}/user');
      HttpRepository<String> repository(String token) => HttpRepository(
        client,
        endpoint,
        (value) => value['login'] as String,
        token: token,
      );
      expect(await repository('test-read').load(), 'wallet-prueba');
      await expectLater(
        repository('').load(),
        throwsA(WeatherFailure.credentials),
      );
      await expectLater(
        repository('test-restricted').load(),
        throwsA(WeatherFailure.credentials),
      );
      expect(statuses, [200, 401, 403]);
      print('Servicio HTTP ejecutado: ${statuses.join(', ')}');
    },
  );
}
