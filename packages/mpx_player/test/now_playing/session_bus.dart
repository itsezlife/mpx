import 'dart:io';

import 'package:dbus/dbus.dart';

/// A session bus of the tests' own: one in this process, or the one the tests
/// were started under when `MPX_TEST_BUS` is `session`, which has to be a
/// private one (`dbus-run-session`).
final class SessionBus {
  SessionBus._(this._address, this._server, this._directory);

  /// Whether the bus is a real daemon's.
  static final bool isDaemon =
      Platform.environment['MPX_TEST_BUS'] == 'session';

  static Future<SessionBus> start() async {
    if (isDaemon) {
      final address = Platform.environment['DBUS_SESSION_BUS_ADDRESS']!;
      return SessionBus._(DBusAddress(address), null, null);
    }
    final directory = Directory.systemTemp.createTempSync('bus');
    final server = DBusServer();
    final address = await server.listenAddress(
      DBusAddress.unix(dir: directory),
    );
    return SessionBus._(address, server, directory);
  }

  final DBusAddress _address;
  final DBusServer? _server;
  final Directory? _directory;
  final List<DBusClient> _clients = [];

  /// Another connection to it, closed with the bus.
  DBusClient connect() {
    final client = DBusClient(
      _address,
      authClient: DBusAuthClient(uid: Platform.isLinux ? null : '501'),
    );
    _clients.add(client);
    return client;
  }

  Future<void> stop() async {
    for (final client in _clients) {
      await client.close();
    }
    await _server?.close();
    _directory?.deleteSync(recursive: true);
  }
}
