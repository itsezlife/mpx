import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_segmentation/mpx_segmentation.dart';
import 'package:mpx_segmentation_example/drawn_still.dart';

void main() => runApp(const MaterialApp(home: SegmentationPage()));

/// Shows a drawn still; a tap on a subject leaves only that one.
class SegmentationPage extends StatefulWidget {
  const SegmentationPage({super.key});

  @override
  State<SegmentationPage> createState() => _SegmentationPageState();
}

class _SegmentationPageState extends State<SegmentationPage> {
  final _segmenter = PlatformSubjectSegmenter();
  ui.Image? _still;
  SegmentedStill? _found;
  SegmentedInstance? _picked;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _segmenter
      ..availability.addListener(_onAvailability)
      ..prepare();
    unawaited(_draw());
  }

  @override
  void dispose() {
    _segmenter.dispose();
    _still?.dispose();
    super.dispose();
  }

  Future<void> _draw() async {
    final still = await DrawnStill.image(2);
    if (!mounted) return still.dispose();
    setState(() => _still = still);
  }

  void _onAvailability() {
    if (_segmenter.availability.value is SegmentationAvailability$Available) {
      unawaited(_segment());
    }
  }

  Future<void> _segment() async {
    try {
      final found = await _segmenter.segment(await DrawnStill.pixels(2));
      if (mounted) setState(() => _found = found);
    } on SegmentationFailed catch (error) {
      if (mounted) setState(() => _failure = error.code);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('mpx_segmentation')),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          FittedBox(
            child: GestureDetector(
              onTapDown: (details) => setState(
                () => _picked = _found?.instanceAt(
                  details.localPosition.dx.floor(),
                  details.localPosition.dy.floor(),
                ),
              ),
              child: CustomPaint(
                size: Size(
                  DrawnStill.width.toDouble(),
                  DrawnStill.height.toDouble(),
                ),
                painter: _CutPainter(_still, _picked),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: _segmenter.availability,
            builder: (context, availability, _) =>
                Text(switch ((_failure, _found)) {
                  (final String code, _) => 'Failed: $code',
                  (_, final SegmentedStill found) =>
                    '${found.instances.length} subjects: tap one',
                  _ => '$availability',
                }),
          ),
        ],
      ),
    ),
  );
}

class _CutPainter extends CustomPainter {
  _CutPainter(this.still, this.picked);

  final ui.Image? still;
  final SegmentedInstance? picked;

  @override
  void paint(Canvas canvas, Size size) {
    if (still case final still?) canvas.drawImage(still, Offset.zero, Paint());
    final picked = this.picked;
    if (picked == null) return;
    // Slow and plain: a real editor uploads the mask as an image.
    final shade = Paint()..isAntiAlias = false;
    for (var y = 0; y < size.height; y += 4) {
      for (var x = 0; x < size.width; x += 4) {
        shade.color = Colors.white.withAlpha(255 - picked.coverageAt(x, y));
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 4, 4), shade);
      }
    }
  }

  @override
  bool shouldRepaint(_CutPainter old) =>
      old.still != still || old.picked != picked;
}
