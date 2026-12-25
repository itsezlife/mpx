import 'package:flutter_test/flutter_test.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_core/testing.dart';

void main() {
  for (final (name, support) in const [
    ('per pixel', AdjustSupport.perPixel),
    ('nothing', AdjustSupport.none),
  ]) {
    group('drawing $name', () {
      VideoEffectChainContract.run(() {
        final fake = FakeVideoEffectChain(support: support);
        return VideoEffectChainHarness(chain: fake, release: fake.release);
      });
    });
  }

  test('counts every call, a repeated value too', () {
    final fake = FakeVideoEffectChain();
    final part = AdjustPart(values: const {AdjustTool.exposure: 0.4});

    fake
      ..setAdjust(part)
      ..setAdjust(part);

    expect(fake.calls, 2);
    expect(fake.adjust.value, part);
  });
}
