import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

void main() {
  OggOpusCodecHarness create() => OggOpusCodecHarness(
    codec: LibopusCodec(),
    unavailable: LibopusCodec.unavailable(),
  );

  OggOpusCodecContract.run(create);
  OggOpusCodecContract.runEditing(create);
}
