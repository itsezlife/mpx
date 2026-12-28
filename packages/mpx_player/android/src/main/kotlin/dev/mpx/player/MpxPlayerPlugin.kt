package dev.mpx.player

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.media3.common.util.UnstableApi
import dev.mpx.core.VideoTone
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.view.TextureRegistry

/**
 * The platform side of `NativePlayerBackend`: one [MpxVideoPlayer] per
 * player id, driven over the Pigeon channel ([PlayerHostApi]) and reporting
 * back through [PlayerFlutterApi].
 */
@UnstableApi
class MpxPlayerPlugin : FlutterPlugin, ActivityAware, PlayerHostApi {
    private lateinit var context: Context
    private lateinit var textures: TextureRegistry
    private lateinit var flutter: PlayerFlutterApi
    private lateinit var device: MpxDeviceProbe
    private lateinit var pictureInPicture: MpxPictureInPicture
    private lateinit var nowPlaying: NowPlayingChannel
    private lateinit var parts: StreamParts
    private var stills: MpxStillExtractor? = null
    private var frames: MpxFrameReaders? = null
    private val players = HashMap<Long, MpxVideoPlayer>()
    private val main = Handler(Looper.getMainLooper())
    private var nextId = 1L

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        textures = binding.textureRegistry
        flutter = PlayerFlutterApi(binding.binaryMessenger)
        parts = StreamParts(flutter)
        device = MpxDeviceProbe(context)
        pictureInPicture =
            MpxPictureInPicture { id, active, dismissed ->
                flutter.onPictureInPictureChange(id, active, dismissed) {}
            }
        nowPlaying = NowPlayingChannel(context, binding.binaryMessenger)
        PlayerHostApi.setUp(binding.binaryMessenger, this)
        stills = MpxStillExtractor().also { PlayerStillHostApi.setUp(binding.binaryMessenger, it) }
        frames = MpxFrameReaders(context).also { PlayerFrameHostApi.setUp(binding.binaryMessenger, it) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        PlayerHostApi.setUp(binding.binaryMessenger, null)
        PlayerStillHostApi.setUp(binding.binaryMessenger, null)
        PlayerFrameHostApi.setUp(binding.binaryMessenger, null)
        stills?.dispose()
        stills = null
        reset()
        frames = null
        nowPlaying.close()
    }

    // --- Activity ----------------------------------------------------------

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        pictureInPicture.attach(binding.activity)
        nowPlaying.attach(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        pictureInPicture.detach()
        nowPlaying.detach()
    }

    // --- Players -----------------------------------------------------------

    override fun reset() {
        players.values.forEach { release(it) }
        players.clear()
        frames?.closeAll()
    }

    override fun create(source: NativePlayerSource, settings: NativePlayerSettings): Long {
        val version = HbcNative.version(source.readerApi)
        // Later versions only append to the table: what this player reads
        // stays where it was.
        check(version >= HbcNative.expectedVersion()) {
            "The bytes cache's native reader speaks version $version; " +
                "this player expects ${HbcNative.expectedVersion()} or later."
        }
        val chain = if (settings.effects) EffectChain(settings.tone?.toVideoTone()) else null
        val id = nextId++
        // On the main thread: a player that is gone by then tells nothing.
        val tap = if (!settings.tapsSound) null else SoundTap { samples, delayMs ->
            main.postDelayed({ if (players.containsKey(id)) flutter.onSound(id, samples) {} }, delayMs)
        }
        players[id] =
            MpxPlayerTrace.section("create", id) {
                MpxVideoPlayer(
                    context = context,
                    id = id,
                    source = source,
                    settings = settings,
                    producer = if (settings.hasPicture) textures.createSurfaceProducer() else null,
                    chain = chain,
                    renderers = MpxRenderersFactory(context, chain, tap),
                    tap = tap,
                    parts = parts,
                    report = { snapshot -> flutter.onSnapshot(snapshot) {} },
                    failedCodecOf = device::failedCodecOf,
                )
            }
        return id
    }

    override fun play(playerId: Long) {
        players[playerId]?.play()
    }

    override fun pause(playerId: Long) {
        players[playerId]?.pause()
    }

    override fun seekTo(playerId: Long, positionUs: Long, seekId: Long) {
        players[playerId]?.seekTo(positionUs, seekId)
    }

    override fun setSpeed(playerId: Long, speed: Double) {
        players[playerId]?.setSpeed(speed)
    }

    override fun setLooping(playerId: Long, looping: Boolean) {
        players[playerId]?.setLooping(looping)
    }

    override fun setVolume(playerId: Long, volume: Double, overMs: Long) {
        players[playerId]?.setVolume(volume, overMs)
    }

    // Android routes the app's sound as a whole.
    override fun setOutputDevice(playerId: Long, deviceId: String?) = Unit

    override fun setSoundTap(playerId: Long, samples: Long, everyMs: Long) {
        players[playerId]?.tapSound(samples.toInt(), everyMs)
    }

    override fun setTone(playerId: Long, tone: NativeTone?) {
        players[playerId]?.setTone(tone?.toVideoTone())
    }

    private fun NativeTone.toVideoTone() = VideoTone(values, curves)

    override fun dispose(playerId: Long) {
        players.remove(playerId)?.let { release(it) }
    }

    private fun release(player: MpxVideoPlayer) {
        pictureInPicture.forget(player.id)
        player.dispose()
    }

    // --- Hardware probe -----------------------------------------------------

    override fun probe(): NativeDeviceProbe = device.probe()

    // --- Picture in picture --------------------------------------------------

    override fun isPictureInPictureSupported(): Boolean = pictureInPicture.isSupported

    override fun startPictureInPicture(playerId: Long) {
        val player = players[playerId] ?: return
        pictureInPicture.start(playerId, player.aspectRatio)
    }

    override fun stopPictureInPicture() = pictureInPicture.stop()

    // --- Outputs of other players -------------------------------------------

    override fun addSoundOutput(pause: Long, release: Long, player: Long): Long =
        throw UnsupportedOperationException("every player here is ExoPlayer")

    override fun removeSoundOutput(output: Long) = Unit
}
