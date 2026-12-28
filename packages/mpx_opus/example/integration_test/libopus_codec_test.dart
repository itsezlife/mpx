import 'package:integration_test/integration_test.dart';
import 'package:mpx_core/testing.dart';
import 'package:mpx_opus/mpx_opus.dart';

/// The library as an app of this platform carries it, against the shared
/// contract.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  OggOpusCodecHarness create() => OggOpusCodecHarness(
    codec: LibopusCodec(),
    unavailable: LibopusCodec.unavailable(),
  );
  OggOpusCodecContract.run(create);
  OggOpusCodecContract.runEditing(create);
}
