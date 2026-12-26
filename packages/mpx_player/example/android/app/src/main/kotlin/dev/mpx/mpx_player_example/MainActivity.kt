package dev.mpx.mpx_player_example

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var probe: SoundProbe? = null
    private var nowPlaying: NowPlayingProbe? = null
    private var library: LibraryProbe? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        probe = SoundProbe(this, flutterEngine.dartExecutor.binaryMessenger)
        nowPlaying = NowPlayingProbe(this, flutterEngine.dartExecutor.binaryMessenger)
        library = LibraryProbe(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        probe?.close()
        probe = null
        nowPlaying?.close()
        nowPlaying = null
        library?.close()
        library = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
