import 'package:meta/meta.dart';

/// Where a sample is read from. Equal sources are one sample.
@immutable
sealed class SampleSource {
  const SampleSource();

  /// The asset [name] of the app, or of [package].
  const factory SampleSource.asset(String name, {String? package}) =
      SampleSource$Asset;

  /// The file at [path] on this device.
  const factory SampleSource.file(String path) = SampleSource$File;
}

/// See [SampleSource.asset].
final class SampleSource$Asset extends SampleSource {
  /// Creates the source.
  const SampleSource$Asset(this.name, {this.package});

  /// The name as the pubspec lists it.
  final String name;

  /// The package that carries the asset, or null for the app itself.
  final String? package;

  /// The key it has in the asset bundle.
  String get key => package == null ? name : 'packages/$package/$name';

  @override
  bool operator ==(Object other) =>
      other is SampleSource$Asset && other.key == key;

  @override
  int get hashCode => Object.hash(SampleSource$Asset, key);

  @override
  String toString() => 'SampleSource.asset($key)';
}

/// See [SampleSource.file].
final class SampleSource$File extends SampleSource {
  /// Creates the source.
  const SampleSource$File(this.path);

  /// The absolute path.
  final String path;

  @override
  bool operator ==(Object other) =>
      other is SampleSource$File && other.path == path;

  @override
  int get hashCode => Object.hash(SampleSource$File, path);

  @override
  String toString() => 'SampleSource.file($path)';
}
