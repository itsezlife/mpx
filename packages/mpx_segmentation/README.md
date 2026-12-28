# mpx_segmentation

Optional subject segmentation for mpx: finds the subjects of a still with the
system's own models, so one can be cut out. No model ships with the package.

## Install

Not published yet. Depend on it from git:

```yaml
dependencies:
  mpx_segmentation:
    git:
      url: https://github.com/itsezlife/mpx.git
      path: packages/mpx_segmentation
```

## Usage

`PlatformSubjectSegmenter` implements `mpx_core`'s `SubjectSegmenter`. Hand it
to whatever takes that seam, or call it yourself:

```dart
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';

final segmenter = PlatformSubjectSegmenter()..prepare();

// Once segmenter.availability is SegmentationAvailability.available():
final found = await segmenter.segment(await PixelImage.read(image));
final tapped = found.instanceAt(x, y);

segmenter.dispose();
```

## Features

- A greyscale mask and its place for each subject; a tap is a lookup in them
- `availability`: preparing with the download's progress, available, or
  unavailable
- An empty result for a still without a subject, not an error
- Failures by code: `unavailable`, `memory`, `malformed`, `failed`
- Diagnostics under category `segmentation` (`SegmentationOp`)

## Platforms

| Platform | Model | Needs |
| --- | --- | --- |
| Android | ML Kit subject segmentation (beta), held by Google Play services | API 24, Play services |
| iOS | Built into the system | iOS 17 |
| macOS | Built into the system | macOS 14 |
| Windows, Linux, web | None | |

Where there is none, `availability` is `unavailable` and nothing throws until
`segment` is called. An iOS simulator is such a place: it cannot run the
model.

### Android

The first `prepare()` downloads the model through Play services; nothing is
downloaded before it. To have the model fetched when the app is installed, add
to the app's `AndroidManifest.xml`, inside `<application>`:

```xml
<meta-data
    android:name="com.google.mlkit.vision.DEPENDENCIES"
    android:value="subject_segment" />
```

ML Kit's own terms apply to an app that links this package.

## Docs

- [Spec](../../docs/spec.md)
- [Package topology (ADR 0001)](../../docs/adr/0001-package-topology.md)
- [Media editor (ADR 0014)](../../docs/adr/0014-media-editor.md)
