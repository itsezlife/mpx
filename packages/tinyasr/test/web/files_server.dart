import 'dart:convert';
import 'dart:io';

import 'package:stream_channel/stream_channel.dart';

/// Serves the sounds of `test/files` and the models to a page; a page has no
/// files of its own. Sends its address, and whether there are models.
Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final models = Platform.environment['TINYASR_TEST_MODELS'];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  channel.sink.add(
    jsonEncode({'port': server.port, 'hasModels': models != null}),
  );
  await for (final request in server) {
    final [folder, name] = request.uri.pathSegments;
    final response = request.response
      // The page is of the test runner's server.
      ..headers.set('access-control-allow-origin', '*');
    final file = File(switch (folder) {
      'models' => '$models/$name',
      _ => 'test/files/$name',
    });
    await response.addStream(file.openRead());
    await response.close();
  }
}
