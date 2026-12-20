import 'dart:io';
import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: writeResponseData,
  onScreenshot: (name, image, [args]) async {
    final directory = Directory('build/evidencias');
    await directory.create(recursive: true);
    await File('${directory.path}/$name.png').writeAsBytes(image);
    return true;
  },
);