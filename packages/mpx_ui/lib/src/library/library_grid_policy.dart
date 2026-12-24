import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mpx_library/mpx_library.dart';
import 'package:mpx_ui/src/library/library_check.dart';
import 'package:mpx_ui/src/viewer/viewer_policy.dart';

/// How a swipe across the grid selects cells.
enum SwipeSelectRule {
  /// A long press on a cell, then a drag over the others.
  longPressDrag,

  /// A horizontal pan that starts past [LibraryGridPolicy.swipeStartInset]
  /// from the leading edge and fails when it moves more than
  /// [LibraryGridPolicy.swipeVerticalSlop] vertically before
  /// [LibraryGridPolicy.swipeHorizontalSlop] horizontally. Scrolling is off
  /// while it runs.
  horizontalPan,
}

/// Where the library grid puts the camera slot.
enum CameraSlotPlacement {
  /// In the all-media album, whatever the column count.
  allMediaAlbum,

  /// In the all-media album at three columns only.
  allMediaAlbumAtThreeColumns,
}

/// What a control that asks for library access does.
enum LibraryAccessStep {
  /// Shows the system's prompt.
  prompt,

  /// Opens the app's settings, where access is granted.
  settings,

  /// Nothing: there is nothing to ask for.
  none,
}

/// The per-platform values of the library grid: columns, gaps, corners, the
/// check, the selection motion, badges, swipe select and the camera slot.
///
/// | | [$Android] | [$IOS] |
/// | --- | --- | --- |
/// | Columns | 3 portrait, 4 landscape or tablet | 3 portrait, 5 landscape |
/// | Gap | 2 dp, and 2 dp padding | 1 pt, cells `floor((w - (n - 1)) / n)` |
/// | First-row outer corners | 16 dp | none |
/// | Check ([LibraryCheckStyle]) | 26, 42 hit | 29, 45 hit |
/// | Selected image | scales to 0.787 over 200 ms | stays |
/// | Duration | bottom-left, medium 12 on a pill after a play mark | bottom-right, semibold 11 over a corner shade |
/// | Kind of item | a live photo's mark, 8 in | one icon at the top left over a corner shade |
/// | Swipe select | long press, then drag | horizontal pan from x > 44 |
/// | Camera slot | all-media album | all-media album at 3 columns |
/// | Camera denied | no slot, a banner in the all-media album | no slot, a banner |
/// | Changes while the viewer is open | deferred | applied |
/// | A denied access | is asked for again, then the settings | the settings |
/// | Press feedback on a check | none | yes |
/// | A second tap on one check | counts | ignored for 0.5 s |
@immutable
final class LibraryGridPolicy {
  /// Creates a policy.
  const LibraryGridPolicy({
    required this.portraitColumns,
    required this.landscapeColumns,
    required this.gap,
    required this.padding,
    required this.floorCells,
    required this.firstRowCornerRadius,
    required this.check,
    required this.checkHitSize,
    required this.selectedImageScale,
    required this.selectionDuration,
    required this.durationAlignment,
    required this.durationFontWeight,
    required this.durationFontSize,
    required this.cornerMarks,
    required this.swipeRule,
    required this.cameraPlacement,
    required this.defersChangesWhileViewerOpen,
    required this.errorHaptic,
    required this.keepsDeniedCameraSlot,
    required this.viewerCheckSize,
    this.selectedStripHeight = 103,
    this.viewerInfoLine = true,
    this.disabledOpacity = 0.3,
    this.swipeStartInset = 44,
    this.swipeVerticalSlop = 5,
    this.swipeHorizontalSlop = 8,
    this.autoScrollEdge = 60,
    this.autoScrollMaxStep = 16,
    this.viewerOverlayFade = const Duration(milliseconds: 180),
    this.viewerOverlayCurve = Curves.decelerate,
    this.selectionCurve = const ViewerAccelerateDecelerateCurve(),
    this.tabletColumns,
    this.tabletShortestSide = 600,
    this.highQualityBadge = true,
    this.viewerTapSelects = true,
    this.captureViewerEvery,
    this.repeatsPrompt = true,
    this.checkPress = false,
    this.checkRepeat = Duration.zero,
  });

  /// Android's values.
  static const LibraryGridPolicy $Android = LibraryGridPolicy(
    portraitColumns: 3,
    landscapeColumns: 4,
    gap: 2,
    padding: 2,
    floorCells: false,
    firstRowCornerRadius: 16,
    check: LibraryCheckStyle.$Android,
    checkHitSize: 42,
    selectedImageScale: 0.787,
    selectionDuration: Duration(milliseconds: 200),
    durationAlignment: AlignmentDirectional.bottomStart,
    durationFontWeight: FontWeight.w500,
    durationFontSize: 12,
    cornerMarks: false,
    tabletColumns: 4,
    swipeRule: SwipeSelectRule.longPressDrag,
    // The range selector: 80 hotspots, each step half as far
    // as the finger is into one (up to 40 at the end).
    autoScrollEdge: 80,
    autoScrollMaxStep: 40,
    cameraPlacement: CameraSlotPlacement.allMediaAlbum,
    defersChangesWhileViewerOpen: true,
    errorHaptic: false,
    keepsDeniedCameraSlot: false,
    viewerCheckSize: 34,
  );

  /// iOS's values.
  static const LibraryGridPolicy $IOS = LibraryGridPolicy(
    portraitColumns: 3,
    landscapeColumns: 5,
    gap: 1,
    padding: 0,
    floorCells: true,
    firstRowCornerRadius: 0,
    check: LibraryCheckStyle.$IOS,
    checkHitSize: 29 + 2 * 8,
    selectedImageScale: 1,
    selectionDuration: Duration(milliseconds: 200),
    durationAlignment: AlignmentDirectional.bottomEnd,
    durationFontWeight: FontWeight.w600,
    durationFontSize: 11,
    cornerMarks: true,
    highQualityBadge: false,
    viewerOverlayFade: Duration(milliseconds: 300),
    viewerOverlayCurve: Curves.easeInOut,
    swipeRule: SwipeSelectRule.horizontalPan,
    cameraPlacement: CameraSlotPlacement.allMediaAlbumAtThreeColumns,
    defersChangesWhileViewerOpen: false,
    errorHaptic: false,
    keepsDeniedCameraSlot: false,
    viewerCheckSize: 29,
    viewerInfoLine: false,
    captureViewerEvery: 10,
    repeatsPrompt: false,
    checkPress: true,
    checkRepeat: Duration(milliseconds: 500),
  );

  /// [$IOS] on iOS and macOS, [$Android] elsewhere.
  static LibraryGridPolicy forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => $IOS,
        _ => $Android,
      };

  /// This policy with the given values changed.
  LibraryGridPolicy copyWith({
    int? portraitColumns,
    int? landscapeColumns,
    int? tabletColumns,
    double? gap,
    double? padding,
    bool? floorCells,
    double? firstRowCornerRadius,
    LibraryCheckStyle? check,
    double? checkHitSize,
    double? selectedImageScale,
    Duration? selectionDuration,
    Curve? selectionCurve,
    AlignmentDirectional? durationAlignment,
    FontWeight? durationFontWeight,
    double? durationFontSize,
    bool? cornerMarks,
    bool? highQualityBadge,
    SwipeSelectRule? swipeRule,
    CameraSlotPlacement? cameraPlacement,
    bool? defersChangesWhileViewerOpen,
    bool? errorHaptic,
    double? viewerCheckSize,
    double? selectedStripHeight,
    bool? viewerInfoLine,
    bool? keepsDeniedCameraSlot,
    double? disabledOpacity,
    double? swipeStartInset,
    double? swipeVerticalSlop,
    double? swipeHorizontalSlop,
    double? autoScrollEdge,
    Duration? viewerOverlayFade,
    Curve? viewerOverlayCurve,
    double? autoScrollMaxStep,
    bool? viewerTapSelects,
    int? captureViewerEvery,
    bool? repeatsPrompt,
    bool? checkPress,
    Duration? checkRepeat,
    double? tabletShortestSide,
  }) => LibraryGridPolicy(
    portraitColumns: portraitColumns ?? this.portraitColumns,
    landscapeColumns: landscapeColumns ?? this.landscapeColumns,
    tabletColumns: tabletColumns ?? this.tabletColumns,
    gap: gap ?? this.gap,
    padding: padding ?? this.padding,
    floorCells: floorCells ?? this.floorCells,
    firstRowCornerRadius: firstRowCornerRadius ?? this.firstRowCornerRadius,
    check: check ?? this.check,
    checkHitSize: checkHitSize ?? this.checkHitSize,
    selectedImageScale: selectedImageScale ?? this.selectedImageScale,
    selectionDuration: selectionDuration ?? this.selectionDuration,
    selectionCurve: selectionCurve ?? this.selectionCurve,
    durationAlignment: durationAlignment ?? this.durationAlignment,
    durationFontWeight: durationFontWeight ?? this.durationFontWeight,
    durationFontSize: durationFontSize ?? this.durationFontSize,
    cornerMarks: cornerMarks ?? this.cornerMarks,
    highQualityBadge: highQualityBadge ?? this.highQualityBadge,
    swipeRule: swipeRule ?? this.swipeRule,
    cameraPlacement: cameraPlacement ?? this.cameraPlacement,
    defersChangesWhileViewerOpen:
        defersChangesWhileViewerOpen ?? this.defersChangesWhileViewerOpen,
    errorHaptic: errorHaptic ?? this.errorHaptic,
    viewerCheckSize: viewerCheckSize ?? this.viewerCheckSize,
    selectedStripHeight: selectedStripHeight ?? this.selectedStripHeight,
    viewerInfoLine: viewerInfoLine ?? this.viewerInfoLine,
    keepsDeniedCameraSlot: keepsDeniedCameraSlot ?? this.keepsDeniedCameraSlot,
    disabledOpacity: disabledOpacity ?? this.disabledOpacity,
    swipeStartInset: swipeStartInset ?? this.swipeStartInset,
    swipeVerticalSlop: swipeVerticalSlop ?? this.swipeVerticalSlop,
    swipeHorizontalSlop: swipeHorizontalSlop ?? this.swipeHorizontalSlop,
    autoScrollEdge: autoScrollEdge ?? this.autoScrollEdge,
    viewerOverlayFade: viewerOverlayFade ?? this.viewerOverlayFade,
    viewerOverlayCurve: viewerOverlayCurve ?? this.viewerOverlayCurve,
    autoScrollMaxStep: autoScrollMaxStep ?? this.autoScrollMaxStep,
    viewerTapSelects: viewerTapSelects ?? this.viewerTapSelects,
    captureViewerEvery: captureViewerEvery ?? this.captureViewerEvery,
    repeatsPrompt: repeatsPrompt ?? this.repeatsPrompt,
    checkPress: checkPress ?? this.checkPress,
    checkRepeat: checkRepeat ?? this.checkRepeat,
    tabletShortestSide: tabletShortestSide ?? this.tabletShortestSide,
  );

  /// Columns in portrait.
  final int portraitColumns;

  /// Columns in landscape.
  final int landscapeColumns;

  /// Columns on a tablet, whichever way it is turned; null to count as any
  /// other screen.
  final int? tabletColumns;

  /// The space between cells, in logical pixels.
  final double gap;

  /// The space around the grid, in logical pixels.
  final double padding;

  /// Whether cell sides are floored to whole pixels (the remainder left at
  /// the trailing edge).
  final bool floorCells;

  /// The radius of the first row's outer corners.
  final double firstRowCornerRadius;

  /// The check's metrics and motion.
  final LibraryCheckStyle check;

  /// The check's hit square.
  final double checkHitSize;

  /// The scale of a selected cell's image.
  final double selectedImageScale;

  /// How long the image's scale takes.
  final Duration selectionDuration;

  /// The curve of the image's scale.
  final Curve selectionCurve;

  /// Where a video's duration sits.
  final AlignmentDirectional durationAlignment;

  /// The duration's weight.
  final FontWeight durationFontWeight;

  /// The duration's size.
  final double durationFontSize;

  /// Whether an item's marks stand bare in the picture's corners, each over a
  /// shade: what it is (live, favourite, slow-motion, time-lapse, video) at
  /// the top start and a video's duration at [durationAlignment]. Otherwise
  /// the duration is on a pill after a play mark, and a live photo alone has
  /// a mark at the top start.
  final bool cornerMarks;

  /// Whether a checked photo sent in high quality says so in a badge.
  final bool highQualityBadge;

  /// How a swipe selects.
  final SwipeSelectRule swipeRule;

  /// Where the camera slot goes.
  final CameraSlotPlacement cameraPlacement;

  /// Whether library changes wait while the picker-mode viewer is open.
  final bool defersChangesWhileViewerOpen;

  /// Whether a refused toggle plays the error haptic.
  final bool errorHaptic;

  /// The check of the picker-mode viewer.
  final double viewerCheckSize;

  /// The height of the picker-mode viewer's strip of selected items.
  final double selectedStripHeight;

  /// Whether the picker-mode viewer's top bar shows an info line under its
  /// title (a video's size, duration and bytes): `$Android` does, `$IOS`
  /// shows no such line.
  final bool viewerInfoLine;

  /// Whether the camera slot stays when camera access is denied (its
  /// builder is told); otherwise it goes and a banner says why.
  final bool keepsDeniedCameraSlot;

  /// The opacity of a cell the selection's gate refuses.
  final double disabledOpacity;

  /// How far from the leading edge a [SwipeSelectRule.horizontalPan] must
  /// start.
  final double swipeStartInset;

  /// The vertical movement that fails a [SwipeSelectRule.horizontalPan]
  /// before it is accepted.
  final double swipeVerticalSlop;

  /// The horizontal movement that accepts a [SwipeSelectRule.horizontalPan].
  final double swipeHorizontalSlop;

  /// How close to the top or bottom edge a swipe auto-scrolls.
  final double autoScrollEdge;

  /// How long a cell's check and marks take to fade out as the viewer opens
  /// on it, and back as the viewer leaves it; zero to switch at once.
  final Duration viewerOverlayFade;

  /// The curve of [viewerOverlayFade].
  final Curve viewerOverlayCurve;

  /// How far a swipe's auto-scroll moves a frame with the finger at the very
  /// edge; less the shallower it is in the band, linearly.
  final double autoScrollMaxStep;

  /// Whether a single tap on a photo in the picker-mode viewer toggles its
  /// selection; a tap on a video plays or pauses it either way, and the
  /// chrome stays.
  final bool viewerTapSelects;

  /// Besides the first capture, every how many captures the viewer opens on
  /// the newest (the 10th, 20th, … on iOS); null for the first only.
  final int? captureViewerEvery;

  /// Whether the system may prompt again for an access the user denied
  /// (`$Android`: until the denial is for good); otherwise only the settings
  /// change it.
  final bool repeatsPrompt;

  /// Whether a cell's check shows a press (`$IOS`); the pictures and the
  /// camera slot never do.
  final bool checkPress;

  /// How long after a tap on a cell's check the next one on the same check
  /// is ignored, so a double tap selects ([$IOS]); zero where every tap
  /// counts.
  final Duration checkRepeat;

  /// What asking for more access takes at [access].
  ///
  /// | Access | [$Android] | [$IOS] |
  /// | --- | --- | --- |
  /// | not determined | prompt | prompt |
  /// | denied | prompt | settings |
  /// | restricted | none | settings |
  /// | limited, partial, full | none | none |
  LibraryAccessStep accessStep(LibraryAccess access) => switch (access) {
    LibraryAccess.notDetermined => LibraryAccessStep.prompt,
    LibraryAccess.denied when repeatsPrompt => LibraryAccessStep.prompt,
    LibraryAccess.restricted when repeatsPrompt => LibraryAccessStep.none,
    LibraryAccess.denied ||
    LibraryAccess.restricted => LibraryAccessStep.settings,
    LibraryAccess.limited ||
    LibraryAccess.partial ||
    LibraryAccess.full => LibraryAccessStep.none,
  };

  /// What follows a [LibraryAccessStep.prompt] that ended at [access]. The
  /// settings, when still denied and the system never [prompted]: the user
  /// tapped and saw nothing. After a prompt the user answered, nothing.
  LibraryAccessStep accessStepAfterPrompt(
    LibraryAccess access, {
    required bool prompted,
  }) => switch (access) {
    LibraryAccess.denied when !prompted => LibraryAccessStep.settings,
    LibraryAccess.denied ||
    LibraryAccess.notDetermined ||
    LibraryAccess.restricted ||
    LibraryAccess.limited ||
    LibraryAccess.partial ||
    LibraryAccess.full => LibraryAccessStep.none,
  };

  /// Whether the [count]th capture opens the viewer.
  bool opensViewerOnCapture(int count) {
    if (count == 1) return true;
    final every = captureViewerEvery;
    return every != null && count > 0 && count % every == 0;
  }

  /// The shortest side from which a screen counts as a tablet.
  final double tabletShortestSide;

  /// The column count for a grid of [size] on a screen of [screen].
  int columnsFor(Size size, {Size? screen}) {
    if (tabletColumns case final columns?
        when (screen ?? size).shortestSide >= tabletShortestSide) {
      return columns;
    }
    return size.width > size.height ? landscapeColumns : portraitColumns;
  }

  /// The side of a cell in a grid [width] wide with [columns] columns.
  double cellExtent(double width, int columns) {
    final free = width - 2 * padding - gap * (columns - 1);
    final side = free / columns;
    return math.max(0, floorCells ? side.floorToDouble() : side);
  }

  /// Whether the camera slot shows at [columns] columns in an album that
  /// [isAllMedia] or not.
  bool showsCameraSlot({required bool isAllMedia, required int columns}) =>
      isAllMedia &&
      switch (cameraPlacement) {
        CameraSlotPlacement.allMediaAlbum => true,
        CameraSlotPlacement.allMediaAlbumAtThreeColumns => columns == 3,
      };
}
