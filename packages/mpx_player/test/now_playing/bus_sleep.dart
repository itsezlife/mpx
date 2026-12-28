import 'package:dbus/dbus.dart';
import 'package:mpx_player/mpx_player.dart';

/// What keeps a desktop awake: its portal, or the screen saver service of one
/// without.
final class BusSleep {
  BusSleep(this._client);

  static const Map<int, NowPlayingWake> _flags = {
    4: NowPlayingWake.app,
    8: NowPlayingWake.screen,
  };

  final DBusClient _client;
  final Map<String, NowPlayingWake> _held = {};
  final List<String> reasons = [];

  Set<NowPlayingWake> get wakes => _held.values.toSet();

  /// Offers the portal.
  Future<void> openPortal() async {
    await _client.registerObject(
      _Served('/org/freedesktop/portal/desktop', (call) async {
        final [_, flags, options] = call.values;
        reasons.add(options.asStringVariantDict()['reason']!.asString());
        final path = '/request/${reasons.length}';
        _held[path] = _flags[flags.asUint32()]!;
        final request = _Served(path, (_) async {
          _held.remove(path);
          return DBusMethodSuccessResponse();
        });
        await _client.registerObject(request);
        return DBusMethodSuccessResponse([DBusObjectPath(path)]);
      }),
    );
    await _own('org.freedesktop.portal.Desktop');
  }

  /// Offers the screen saver service.
  Future<void> openScreenSaver() async {
    await _client.registerObject(
      _Served('/org/freedesktop/ScreenSaver', (call) async {
        switch (call.name) {
          case 'Inhibit':
            reasons.add(call.values[1].asString());
            _held['${reasons.length}'] = NowPlayingWake.screen;
            return DBusMethodSuccessResponse([DBusUint32(reasons.length)]);
          default:
            _held.remove('${call.values.single.asUint32()}');
            return DBusMethodSuccessResponse();
        }
      }),
    );
    await _own('org.freedesktop.ScreenSaver');
  }

  Future<void> _own(String name) => _client.requestName(name);
}

final class _Served extends DBusObject {
  _Served(String path, this._answer) : super(DBusObjectPath(path));

  final Future<DBusMethodResponse> Function(DBusMethodCall call) _answer;

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) =>
      _answer(call);
}
