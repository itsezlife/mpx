import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:mpx_speech_bench/bench.dart';
import 'package:mpx_speech_bench/live_bench.dart';

/// Where the app finds its models and sounds; see the README.
const String _folder = '/sdcard/Android/data/dev.mpx.speech_bench/files/bench';

/// Built with `--dart-define=LIVE=true` it measures live speech.
const bool _isLive = bool.fromEnvironment('LIVE');

void main() => runApp(const MaterialApp(home: BenchPage()));

/// Runs the bench and shows its lines under something that moves: a frame the
/// recogniser costs the interface is counted, and seen.
class BenchPage extends StatefulWidget {
  const BenchPage({super.key});

  @override
  State<BenchPage> createState() => _BenchPageState();
}

class _BenchPageState extends State<BenchPage> {
  final List<String> _lines = [];
  final List<Duration> _frames = [];

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    unawaited(_run());
  }

  void _onTimings(List<FrameTiming> timings) => _frames.addAll(
    timings.map(
      (frame) => Duration(
        microseconds: math.max(
          frame.buildDuration.inMicroseconds,
          frame.rasterDuration.inMicroseconds,
        ),
      ),
    ),
  );

  Future<void> _run() async {
    try {
      await (_isLive
          ? LiveBench(_folder, _tell).run()
          : Bench(_folder, _tell).run());
      // Whatever it is, it belongs on the screen and in the log.
      // ignore: avoid_catches_without_on_clauses
    } catch (error) {
      _tell('failed: $error');
    }
  }

  void _tell(String line) {
    final late = _frames.where((frame) => frame.inMilliseconds >= 8).length;
    final whole = '$line [${_frames.length} frames, $late of them over 8 ms]';
    _frames.clear();
    // For `adb logcat`.
    // ignore: avoid_print
    print('BENCH $whole');
    if (mounted) setState(() => _lines.add(whole));
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [for (final line in _lines) Text(line)],
            ),
          ),
        ],
      ),
    ),
  );
}
