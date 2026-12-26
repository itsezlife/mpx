import 'dart:io';
import 'dart:typed_data';

import 'package:http_bytes_cache/http_bytes_cache.dart';
import 'package:mpx_player/src/native/native_player_backend.dart';
import 'package:mpx_player/src/source/player_source.dart';

/// The whole of a [PlayerSource]: a file on the device as it is, anything else
/// through the bytes cache, which keeps it.
final class PcmSourceBytes {
  /// Creates a reader over [ranged].
  const PcmSourceBytes(this.ranged, {this.watchSource});

  /// The bytes cache.
  final RangedBytes ranged;

  /// The account of what is downloaded, per source; see
  /// [NativePlayerBackend.new].
  final PlayerSourceWatch? watchSource;

  /// Reads [source]; ends with an error once [cancel] fires.
  Future<Uint8List> read(PlayerSource source, CancelToken cancel) async {
    final PlayerSource(:request) = source;
    if (source.kind == PlayerSourceKind.local) {
      return File.fromUri(request.url).readAsBytes();
    }
    final resource = await ranged.open(request);
    final reader = watchSource?.call(request);
    final landings = reader == null
        ? null
        : resource.events.listen((event) {
            if (event is! RangeLanded) return;
            reader.report(resource.ranges.coveredBytes, resource.totalLength);
          });
    try {
      // The first bytes tell the length, which reading to the end needs.
      await resource.ensure(const ByteRange(0, 1), cancelToken: cancel);
      return await resource.read(const ByteRange(0), cancelToken: cancel);
    } finally {
      await landings?.cancel();
      reader?.close();
      await resource.close();
    }
  }
}
