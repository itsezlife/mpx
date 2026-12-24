import 'package:flutter/widgets.dart';

/// The scroll view of one of a file browser's lists.
///
/// The shown list scrolls on the host's [controller]; a list that leaves
/// takes one of its own, with the offset it has. A list starts at
/// [initialOffset] from its first frame, whatever the host's controller
/// starts at.
class FileScrollView extends StatefulWidget {
  /// Creates the view over [slivers].
  const FileScrollView({
    required this.controller,
    required this.initialOffset,
    required this.slivers,
    required this.nearEnd,
    required this.onNearEnd,
    this.onOffset,
    this.physics,
    this.dismissesKeyboard = false,
    super.key,
  });

  /// The host's controller, or null for one of the view's own.
  final ScrollController? controller;

  /// Where the list starts.
  final double initialOffset;

  /// The physics, or null for the platform's.
  final ScrollPhysics? physics;

  /// Hears the offset as the list scrolls.
  final ValueChanged<double>? onOffset;

  /// How far from the end [onNearEnd] is called.
  final double nearEnd;

  /// Called whenever the end is near, also when the list does not fill the
  /// view.
  final VoidCallback onNearEnd;

  /// Whether a drag hides the keyboard.
  final bool dismissesKeyboard;

  /// What scrolls.
  final List<Widget> slivers;

  @override
  State<FileScrollView> createState() => _FileScrollViewState();
}

class _FileScrollViewState extends State<FileScrollView> {
  ScrollController? _own;

  ScrollController get _controller =>
      widget.controller ?? (_own ??= ScrollController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollUpdateNotification) {
      widget.onOffset?.call(notification.metrics.pixels);
      _check(notification.metrics);
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.depth == 0) _check(notification.metrics);
    return false;
  }

  void _check(ScrollMetrics metrics) {
    if (metrics.extentAfter < widget.nearEnd) widget.onNearEnd();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            controller: _controller,
            primary: false,
            physics: widget.physics,
            keyboardDismissBehavior: widget.dismissesKeyboard
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : ScrollViewKeyboardDismissBehavior.manual,
            slivers: [
              SliverToBoxAdapter(child: _StartAt(widget.initialOffset)),
              ...widget.slivers,
            ],
          ),
        ),
      );
}

/// Puts the scroll view around it at [offset] as it is first built, before
/// it is laid out, so no frame shows another place.
class _StartAt extends StatefulWidget {
  const _StartAt(this.offset);

  final double offset;

  @override
  State<_StartAt> createState() => _StartAtState();
}

class _StartAtState extends State<_StartAt> {
  bool _placed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_placed) return;
    _placed = true;
    Scrollable.of(context).position.correctPixels(widget.offset);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
