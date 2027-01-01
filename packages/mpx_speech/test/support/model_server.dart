import 'dart:async';
import 'dart:io';

/// A server of files on this machine. It answers ranges, by way of a redirect
/// like a repository that has its files elsewhere.
final class ModelServer {
  ModelServer._(this._server) {
    _server.listen((request) => unawaited(_answer(request)));
  }

  static Future<ModelServer> start() async =>
      ModelServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// The bodies, by path.
  final Map<String, List<int>> files = {};

  /// The ranges that were asked for, where the files are; null for none.
  List<String?> get ranges => [for (final (_, range) in asked) range];

  /// The files that were asked for, each with its range.
  final List<(String path, String? range)> asked = [];

  /// The headers of the requests, as they came first.
  final List<Map<String, List<String>>> headers = [];

  /// How many bytes an answer has before the connection breaks; null for all.
  int? breaksAfter;

  bool servesRanges = true;

  /// What the answer for a file waits for, by path.
  final Map<String, Future<void>> waits = {};

  Uri get root => Uri.parse('http://127.0.0.1:${_server.port}/repository/');

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    final [from, ...path] = request.uri.pathSegments;
    final file = files[path.join('/')];
    if (file == null) {
      response.statusCode = HttpStatus.notFound;
      return response.close();
    }
    if (from == 'repository') {
      final headers = <String, List<String>>{};
      request.headers.forEach((name, values) => headers[name] = values);
      this.headers.add(headers);
      return response.redirect(
        request.requestedUri.replace(pathSegments: ['elsewhere', ...path]),
      );
    }
    await waits[path.join('/')];
    final range = request.headers.value(HttpHeaders.rangeHeader);
    asked.add((path.join('/'), range));
    var start = 0;
    if (range != null && servesRanges) {
      start = int.parse(range.substring('bytes='.length, range.length - 1));
      response
        ..statusCode = HttpStatus.partialContent
        ..headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${file.length - 1}/${file.length}',
        );
    }
    final body = file.sublist(start);
    response.contentLength = body.length;
    final breaksAfter = this.breaksAfter;
    if (breaksAfter == null || breaksAfter >= body.length) {
      response.add(body);
      return response.close();
    }
    final socket = await response.detachSocket();
    socket.add(body.sublist(0, breaksAfter));
    await socket.flush();
    socket.destroy();
  }
}
