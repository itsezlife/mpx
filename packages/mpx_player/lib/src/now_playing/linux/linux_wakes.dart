import 'package:dbus/dbus.dart';
import 'package:mpx_player/src/now_playing/linux/settling.dart';
import 'package:mpx_player/src/now_playing/now_playing_state.dart';

/// Keeps the device and its screen awake through the desktop.
///
/// The bus ends what an app holds when the app leaves it, however it ends.
final class LinuxWakes {
  /// Creates it over the bus [_connect] gives; [_reason] is what the desktop
  /// says to who asks why it is awake.
  LinuxWakes(this._connect, this._reason);

  static const String _portal = 'org.freedesktop.portal';
  static const Map<NowPlayingWake, int> _flags = {
    NowPlayingWake.app: 4,
    NowPlayingWake.screen: 8,
  };

  final DBusClient Function() _connect;
  final String _reason;
  final Map<NowPlayingWake, Future<void> Function()> _held = {};
  late final Settling _job = Settling(_settle);
  Set<NowPlayingWake> _wanted = const {};

  /// Ends once the desktop knows what was asked for last.
  Future<void> get settled => _job.settled;

  /// Keeps [wakes] awake and nothing else.
  void keep(Set<NowPlayingWake> wakes) {
    _wanted = wakes;
    if (wakes.length != _held.length || !wakes.every(_held.containsKey)) {
      _job.ask();
    }
  }

  Future<void> _settle() async {
    for (final wake in NowPlayingWake.values) {
      final isWanted = _wanted.contains(wake);
      if (isWanted == _held.containsKey(wake)) continue;
      if (isWanted) {
        if (await _hold(wake) case final release?) _held[wake] = release;
      } else {
        await _held.remove(wake)!();
      }
    }
  }

  /// Gives what releases [wake], or null where nobody keeps it.
  Future<Future<void> Function()?> _hold(NowPlayingWake wake) async {
    try {
      return await _askPortal(wake);
    } on DBusMethodResponseException {
      if (wake != NowPlayingWake.screen) return null;
    }
    try {
      return await _askScreenSaver();
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<Future<void> Function()> _askPortal(NowPlayingWake wake) async {
    final bus = _connect();
    final answer =
        await DBusRemoteObject(
          bus,
          name: '$_portal.Desktop',
          path: DBusObjectPath('/org/freedesktop/portal/desktop'),
        ).callMethod('$_portal.Inhibit', 'Inhibit', [
          const DBusString(''),
          DBusUint32(_flags[wake]!),
          DBusDict.stringVariant({'reason': DBusString(_reason)}),
        ], replySignature: DBusSignature('o'));
    final request = DBusRemoteObject(
      bus,
      name: '$_portal.Desktop',
      path: answer.returnValues.single.asObjectPath(),
    );
    return () => request.callMethod('$_portal.Request', 'Close', const []);
  }

  Future<Future<void> Function()> _askScreenSaver() async {
    const name = 'org.freedesktop.ScreenSaver';
    final saver = DBusRemoteObject(
      _connect(),
      name: name,
      path: DBusObjectPath('/org/freedesktop/ScreenSaver'),
    );
    final answer = await saver.callMethod(name, 'Inhibit', [
      DBusString(_reason),
      DBusString(_reason),
    ], replySignature: DBusSignature('u'));
    return () => saver.callMethod(name, 'UnInhibit', answer.returnValues);
  }
}
