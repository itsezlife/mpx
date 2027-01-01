import 'package:test/test.dart';
import 'package:tinyasr/tinyasr.dart';

void main() {
  test('the library the hook delivered loads and tells its version', () {
    expect(
      TinyasrLibrary.availability,
      isA<TinyasrAvailable>().having((a) => a.version, 'version', 10),
    );
  });
}
