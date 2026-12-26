import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

void main() {
  OggOpusCodecContract.run(
    () => OggOpusCodecHarness(
      codec: LibopusCodec(),
      unavailable: LibopusCodec.unavailable(),
    ),
  );
}
