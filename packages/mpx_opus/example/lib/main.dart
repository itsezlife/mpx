import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:mpx_core/mpx_core.dart';
import 'package:mpx_opus/mpx_opus.dart';

void main() => runApp(const MaterialApp(home: CodecPage()));

/// Writes ten seconds of a drawn sound, reads them back and says what it took.
class CodecPage extends StatefulWidget {
  const CodecPage({super.key});

  @override
  State<CodecPage> createState() => _CodecPageState();
}

class _CodecPageState extends State<CodecPage> {
  static const int _seconds = 10;

  final OggOpusCodec _codec = LibopusCodec();
  String _report = 'Working';
  AudioWaveform? _waveform;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final sound = Float32List.fromList([
      for (var i = 0; i < OggOpusCodec.sampleRate * _seconds; i++)
        .5 * math.sin(i / 25) * math.sin(i / 40000),
    ]);
    try {
      final watch = Stopwatch()..start();
      final encoder = await _codec.startEncoder(
        const OggOpusSettings(bitrate: 32000),
      );
      final file = Uint8List.fromList([
        ...await encoder.add(sound),
        ...await encoder.finish(),
      ]);
      final encoded = watch.elapsedMilliseconds;
      watch.reset();
      final decoder = await _codec.openDecoder(file);
      final heard = await decoder.read(decoder.length);
      await decoder.close();
      if (!mounted) return;
      setState(() {
        _waveform = (AudioWaveformBuilder()..add(heard)).waveform;
        _report =
            '$_seconds s in ${file.length} bytes\n'
            'written in $encoded ms, read in ${watch.elapsedMilliseconds} ms\n'
            '${heard.length} of ${sound.length} samples';
      });
    } on OggOpusFailed catch (error) {
      if (mounted) setState(() => _report = 'Failed: ${error.code}');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 24,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 1,
            children: [
              for (final peak in _waveform?.peaks ?? const <int>[])
                Container(
                  width: 2,
                  height: 2.0 + peak,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
          Text(_report, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}
