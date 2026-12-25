/// Subject segmentation over the system's own models: the implementation of
/// `mpx_core`'s `SubjectSegmenter`, for cutting a subject out of a still.
///
/// Create a `PlatformSubjectSegmenter` and hand it to whatever takes the
/// seam. No model ships with the package.
library;

export 'src/diagnostics/segmentation_op.dart';
export 'src/segmenter/platform_subject_segmenter.dart';
