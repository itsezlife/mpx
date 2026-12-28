package dev.mpx.player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Surface
import android.os.SystemClock
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.DecoderReuseEvaluation
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultLoadControl.DEFAULT_VIDEO_BUFFER_SIZE as DEFAULT_VIDEO_BUFFER_BYTES
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.analytics.AnalyticsListener
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import dev.mpx.core.MpxSoundAttributes
import dev.mpx.core.MpxSoundOutputs
import dev.mpx.core.VideoTone
import io.flutter.view.TextureRegistry

/**
 * One ExoPlayer drawing into its own [TextureRegistry.SurfaceProducer] and
 * reading its bytes through the bytes cache's native reader: a progressive
 * file by its cache key, or an HLS stream whose parts Dart hands over one by
 * one ([parts]). Without a producer it is sound alone: a video track of its
 * media is never decoded.
 *
 * Reports a whole snapshot to Dart on every change and every 100 ms while it
 * plays, and that it moves only once its sound does ([PlayheadStart]). Dart
 * extrapolates the playhead in between and slews it onto each report (the
 * player's position lags the clock at speeds above 1, where the audio is
 * time-stretched). Every call is on the main thread, where ExoPlayer's
 * listeners run too.
 */
@UnstableApi
internal class MpxVideoPlayer(
    context: Context,
    val id: Long,
    source: NativePlayerSource,
    settings: NativePlayerSettings,
    private val producer: TextureRegistry.SurfaceProducer?,
    private val chain: EffectChain?,
    renderers: MpxRenderersFactory,
    private val tap: SoundTap?,
    parts: StreamParts,
    private val report: (NativePlayerSnapshot) -> Unit,
    private val failedCodecOf: (PlaybackException, String?) -> String?,
) : Player.Listener {
    private val readers = OpenReaders(source.readerApi)
    private val handler = Handler(Looper.getMainLooper())
    private val exo: ExoPlayer
    private val sound: SilencedAudioSink?
    private val soundOutput: Long
    // Both written on the main thread, read by the load control on the playback
    // thread.
    @Volatile private var prepared = false
    @Volatile private var firstFrame = false
    private var seekId = settings.seekId
    private var looping = settings.looping
    private var volume = settings.volume

    private val fastPitch = settings.pitchWhenFaster?.toFloat() ?: FAST_PITCH
    private var error: String? = null
    private var failedCodec: String? = null
    private var disposed = false
    private var surfaceSize: Pair<Int, Int>? = null

    // The frame the picture stands on, for a player with a chain, and whether
    // the chain may hold frames drawn with an older tone.
    private val standing = StandingFrame()
    private var toneChanged = false

    // The seeks of a paused player, and the look now and then at the one under
    // way.
    private val seeks = SeekQueue()
    private val seekCheck = Runnable { checkSeek() }
    private val settle = Runnable { if (standing.settle(moves)) send() }

    private val tick =
        object : Runnable {
            override fun run() {
                if (disposed) return
                val wasAwaited = start.isAwaited
                if (!wasAwaited || movesNow()) send()
                val nextMs = if (start.isAwaited) PlayheadStart.CHECK_MS else TICK_MS
                if (exo.isPlaying || exo.isLoading) handler.postDelayed(this, nextMs)
            }
        }

    // Whether its sound started since it says it plays.
    private val start = PlayheadStart()

    // The decoders' set-up times, as marks in the system trace. Reported on
    // the main thread, after the fact: the detail says when (elapsed
    // realtime) and how long.
    private val decoders =
        object : AnalyticsListener {
            override fun onVideoDecoderInitialized(
                eventTime: AnalyticsListener.EventTime,
                decoderName: String,
                initializedTimestampMs: Long,
                initializationDurationMs: Long,
            ) = MpxPlayerTrace.mark(
                "video-decoder",
                id,
                "init=${initializationDurationMs}ms at=${initializedTimestampMs}ms $decoderName",
            )

            override fun onAudioDecoderInitialized(
                eventTime: AnalyticsListener.EventTime,
                decoderName: String,
                initializedTimestampMs: Long,
                initializationDurationMs: Long,
            ) = MpxPlayerTrace.mark(
                "audio-decoder",
                id,
                "init=${initializationDurationMs}ms at=${initializedTimestampMs}ms $decoderName",
            )

            // When the first sound after a start or a seek leaves the device, on
            // the wall clock.
            override fun onAudioPositionAdvancing(
                eventTime: AnalyticsListener.EventTime,
                playoutStartSystemTimeMs: Long,
            ) {
                Log.d(TAG, "player $id sounds from $playoutStartSystemTimeMs")
                MpxPlayerTrace.mark("first-sound", id, "at=${playoutStartSystemTimeMs}ms")
            }

            // The chain's surface waits for the video's size, and the first
            // frame for the surface: not until the next tick.
            override fun onVideoInputFormatChanged(
                eventTime: AnalyticsListener.EventTime,
                format: Format,
                decoderReuseEvaluation: DecoderReuseEvaluation?,
            ) {
                if (chain != null) send()
            }
        }

    // The surface the player draws into now; null while the engine has taken
    // it back. Declared before init, which attaches the first one.
    private var surface: Surface? = null

    init {
        Log.d(TAG, "player $id create")
        val mediaSource = mediaSourceOf(context, source, parts)
        exo =
            MpxPlayerTrace.section("exo-build", id) {
                ExoPlayer.Builder(context, renderers)
                    .setLooper(Looper.getMainLooper())
                    // The app's sound arbiter owns the focus and the noisy-output
                    // rule, so ExoPlayer handles neither.
                    .setAudioAttributes(attributes(MpxSoundAttributes()), /* handleAudioFocus= */ false)
                    .setHandleAudioBecomingNoisy(false)
                    // Otherwise the playback loop sleeps until the output wants
                    // more sound, a quarter of a second at a time: the position
                    // it reads moves in such steps, and the sound passes the tap
                    // in such bursts.
                    .experimentalSetDynamicSchedulingEnabled(false)
                    .setLoadControl(
                        PreparedLoadControl(
                            loadControl(),
                            aheadUs = settings.preparedBufferMs * 1000,
                            bytes = settings.preparedBufferBytes.toInt(),
                            // Sound alone has no frame to wait for: it is ready
                            // once it was.
                            ready = { firstFrame || (producer == null && prepared) },
                        ),
                    )
                    .build()
            }
        sound = renderers.sound?.also { sound ->
            val playback = Handler(exo.playbackLooper)
            sound.onPlayback = { task, delayMs -> playback.postDelayed(task, delayMs) }
        }
        soundOutput =
            MpxSoundOutputs.add(
                pause = ::pauseAhead,
                attributes = { told ->
                    handler.post {
                        if (!disposed) exo.setAudioAttributes(attributes(told), /* handleAudioFocus= */ false)
                    }
                },
            )
        exo.addListener(this)
        exo.addAnalyticsListener(decoders)
        exo.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        exo.playbackParameters = playbackParameters(settings.speed)
        goToVolume(settings.volume, overMs = 0)
        if (producer == null) {
            exo.trackSelectionParameters =
                exo.trackSelectionParameters.buildUpon()
                    .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, /* disabled= */ true)
                    .build()
        }
        exo.playWhenReady = settings.playing
        producer?.setCallback(
            object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() {
                    if (!disposed) attachSurface("available")
                }

                // Under memory pressure the engine drops the surface and hands
                // a new one over on resume; the player must let go meanwhile.
                // Only the surface it holds is cleared: a cleanup that comes
                // after a newer surface was attached never clears that one.
                override fun onSurfaceCleanup() {
                    if (!disposed) detachSurface("cleanup")
                }
            },
        )
        if (producer == null) {
            // Nothing to draw into.
        } else if (chain == null) {
            attachSurface("create")
        } else {
            chain.install(exo)
            chain.follow(exo) { timeUs, atNs ->
                val ms = maxOf(0, (atNs - System.nanoTime()) / 1_000_000)
                handler.postDelayed({ onFrameShown(timeUs) }, ms + TEXTURE_MS)
            }
            // Not drawn into before its size is known, but made: the copying
            // producer cannot be released without having had one.
            producer.surface
        }
        MpxPlayerTrace.section("prepare", id) {
            exo.setMediaSource(mediaSource, settings.startAtUs / 1000)
            exo.prepare()
        }
        send()
    }

    // The usage decides where Android lets it be heard.
    private fun attributes(told: MpxSoundAttributes) =
        AudioAttributes.Builder()
            .setUsage(
                if (told.usage == "voiceCommunication") C.USAGE_VOICE_COMMUNICATION
                else C.USAGE_MEDIA,
            )
            .setContentType(
                when {
                    producer != null -> C.AUDIO_CONTENT_TYPE_MOVIE
                    told.content == "music" -> C.AUDIO_CONTENT_TYPE_MUSIC
                    else -> C.AUDIO_CONTENT_TYPE_SPEECH
                },
            )
            .build()

    // A system event the arbiter armed: the sound stops now, on whatever thread
    // this is, and the player follows once the main thread is free. Dart is
    // told that the playhead stands, not that its host paused.
    private fun pauseAhead() {
        sound?.silence()
        handler.post {
            if (!disposed) exo.playWhenReady = false
        }
    }

    // When playback starts: Media3's defaults wait for a second of media
    // before the first start and two after a stall, the thresholds of a
    // network stream it cannot see the cost of. Here every read is from the
    // bytes cache's sparse file, a local read once the bytes landed, and the
    // cache fetches ahead of the loader on its own: a tenth of a second
    // starts at once, as soon as the first frame and the first audio are
    // decoded. After a stall the network has proved slower than the media,
    // so a second of it is waited for (half the default), which keeps a slow
    // link from stalling again every few frames. The buffer it keeps
    // ahead is unchanged once it has played; before that it is capped
    // ([PreparedLoadControl]).
    //
    // The bytes it keeps are capped at a quarter of the Java heap: Media3's
    // default for a video (about 131 MB, 50 s of a high-bitrate recording)
    // outgrows an app without a large heap (256 MB) and ends in an
    // OutOfMemoryError; the cap applies before the duration targets.
    private fun loadControl() =
        DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                DefaultLoadControl.DEFAULT_MAX_BUFFER_MS,
                START_BUFFER_MS,
                RESTART_BUFFER_MS,
            )
            .setTargetBufferBytes(bufferBytes())
            .setPrioritizeTimeOverSizeThresholds(false)
            .build()

    private fun bufferBytes(): Int {
        val quarter = Runtime.getRuntime().maxMemory() / 4
        return minOf(quarter, DEFAULT_VIDEO_BUFFER_BYTES.toLong()).toInt()
    }

    private fun mediaSourceOf(
        context: Context,
        source: NativePlayerSource,
        parts: StreamParts,
    ): MediaSource {
        // A file on the device (a media library item's content URI) is read
        // in place: Media3's default source opens file and content URIs.
        source.fileUrl?.let { file ->
            return ProgressiveMediaSource.Factory(DefaultDataSource.Factory(context))
                .createMediaSource(MediaItem.fromUri(Uri.parse(file)))
        }
        val playlist = source.playlistUrl
        val stream = source.streamId
        if (playlist != null && stream != null) {
            return HlsMediaSource.Factory(
                    StreamPartDataSource.Factory(parts, stream, source.readerApi, readers, id),
                )
                .createMediaSource(
                    MediaItem.Builder()
                        .setUri(Uri.parse(playlist))
                        .setMimeType(MimeTypes.APPLICATION_M3U8)
                        .build(),
                )
        }
        return ProgressiveMediaSource.Factory(
                HbcDataSource.Factory(source.readerApi, source.cacheKey, readers, id),
            )
            .createMediaSource(
                MediaItem.Builder()
                    .setUri(Uri.parse("$SCHEME://${Uri.encode(source.cacheKey)}"))
                    .setMimeType(source.mimeType)
                    .build(),
            )
    }

    private fun attachSurface(reason: String) {
        val producer = producer ?: return
        // A chain draws at the surface's own size, so not before it has one.
        val size = surfaceSize
        if (chain != null && size == null) return
        val next = producer.surface
        if (next === surface) return
        Log.d(TAG, "player $id surface $next ($reason), texture ${producer.id()}")
        surface = next
        MpxPlayerTrace.section("set-surface", id, reason) {
            if (chain != null && size != null) {
                chain.show(exo, next, size.first, size.second)
            } else {
                exo.setVideoSurface(next)
            }
        }
    }

    // Returns once nothing draws into it any more.
    private fun detachSurface(reason: String) {
        val held = surface ?: return
        Log.d(TAG, "player $id clears surface $held ($reason)")
        exo.clearVideoSurface(held)
        surface = null
    }

    fun play() {
        if (disposed) return
        Log.d(TAG, "player $id play")
        // Playing at the end of a pass that does not loop starts it again.
        if (exo.playbackState == Player.STATE_ENDED) {
            seek(0)
        } else if (seeks.nextUs != null) {
            // From where the finger was last, not from where the seek under way
            // goes, and without waiting for that one.
            endSeek()
        } else {
            dropFramesAhead()
        }
        sound?.unsilence()
        exo.playWhenReady = true
        send()
    }

    // The chain holds frames ahead, and those of a paused player are drawn
    // already when its tone changes: played on, they would show the older one.
    // Only a seek has them drawn again, so the player starts from one to the
    // frame it stands on: the first at or after the whole millisecond.
    private fun dropFramesAhead() {
        if (toneChanged) seek(standing.redrawUs ?: (exo.currentPosition * 1000))
    }

    // What the chain draws from here on has the tone of now.
    private fun seek(positionUs: Long) {
        toneChanged = false
        standing.sought(positionUs)
        exo.seekTo(positionUs / 1000)
    }

    private val moves: Boolean
        get() = exo.playWhenReady && exo.playbackState != Player.STATE_ENDED

    private fun onFrameShown(timeUs: Long) {
        if (disposed) return
        val isThere = exo.playbackState != Player.STATE_BUFFERING
        if (standing.shown(timeUs, moves, isThere)) send()
        settleSoon()
    }

    // Stands, unless another frame comes before.
    private fun settleSoon() {
        if (chain == null) return
        handler.removeCallbacks(settle)
        if (!moves) handler.postDelayed(settle, SETTLE_MS)
    }

    fun pause() {
        if (disposed) return
        Log.d(TAG, "player $id pause")
        sound?.unsilence()
        exo.playWhenReady = false
        settleSoon()
        send()
    }

    fun seekTo(positionUs: Long, id: Long) {
        if (disposed) return
        seekId = id
        if (exo.playWhenReady || seeks.asks(positionUs)) startSeek(positionUs)
        send()
    }

    private fun startSeek(positionUs: Long) {
        // A read blocked on bytes the seek no longer needs would hold the
        // loader until they land.
        readers.cancelAll()
        Log.d(TAG, "player $id seek ${positionUs / 1000} ms")
        seek(positionUs)
        handler.removeCallbacks(seekCheck)
        if (exo.playWhenReady) {
            seeks.stop()
        } else {
            seeks.started(SystemClock.elapsedRealtime())
            handler.postDelayed(seekCheck, SeekQueue.CHECK_MS)
        }
    }

    private fun checkSeek() {
        val isGivenUp =
            seeks.isGivenUp(
                nowMs = SystemClock.elapsedRealtime(),
                waitMs = readers.waitMs,
                hasMedia = exo.bufferedPosition > exo.currentPosition,
            )
        if (isGivenUp) endSeek() else handler.postDelayed(seekCheck, SeekQueue.CHECK_MS)
    }

    // Its frame shows, or it is not waited for any longer.
    private fun endSeek() {
        handler.removeCallbacks(seekCheck)
        seeks.ended()?.let(::startSeek)
    }

    fun setSpeed(speed: Double) {
        if (disposed) return
        Log.d(TAG, "player $id speed $speed")
        exo.playbackParameters = playbackParameters(speed)
        send()
    }

    // A faster pass lowers the pitch a little, so speech sped up does not
    // sound thin.
    private fun playbackParameters(speed: Double) =
        PlaybackParameters(speed.toFloat(), if (speed > 1.0) fastPitch else 1f)

    fun setLooping(looping: Boolean) {
        if (disposed) return
        this.looping = looping
        exo.repeatMode = if (looping) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
        send()
    }

    fun setVolume(volume: Double, overMs: Long) {
        if (disposed) return
        goToVolume(volume, overMs)
        send()
    }

    // The way is made on the playback thread, which goes on while the main one
    // is busy.
    private fun goToVolume(volume: Double, overMs: Long) {
        this.volume = volume
        val sound = sound
        if (sound == null) exo.volume = volume.toFloat() else sound.goToVolume(volume.toFloat(), overMs)
    }

    /** Tells of the last [samples] of the sound every [everyMs]; 0 stop it. */
    fun tapSound(samples: Int, everyMs: Long) {
        if (samples > 0) tap?.listen(samples, everyMs) else tap?.stop()
    }

    /**
     * Draws the coming frames with [tone], or untouched when null. A player
     * without a chain ignores it.
     */
    fun setTone(tone: VideoTone?) {
        if (chain == null || disposed) return
        chain.tone = tone
        toneChanged = true
        // Told to play a moment ago, it still stands: what comes next must not
        // be of the older tone.
        if (moves && standing.atUs != null) dropFramesAhead()
    }

    /** The picture's shown aspect ratio, or null before the first format. */
    val aspectRatio: Pair<Int, Int>?
        get() {
            val format = exo.videoFormat ?: return null
            if (format.width <= 0 || format.height <= 0) return null
            val odd = (format.rotationDegrees / 90) % 2 != 0
            return if (odd) format.height to format.width else format.width to format.height
        }

    fun dispose() {
        if (disposed) return
        Log.d(TAG, "player $id release")
        disposed = true
        MpxSoundOutputs.remove(soundOutput)
        handler.removeCallbacksAndMessages(null)
        // Wake the loader before release waits for it.
        readers.cancelAll()
        exo.removeListener(this)
        exo.release()
        producer?.release()
    }

    // --- Player.Listener ---------------------------------------------------

    override fun onPlaybackStateChanged(playbackState: Int) {
        Log.d(TAG, "player $id state $playbackState")
        if (playbackState == Player.STATE_READY) {
            if (!prepared) MpxPlayerTrace.mark("ready", id)
            prepared = true
        }
        if (playbackState == Player.STATE_ENDED) settleSoon()
        // Ready again after a seek only with its frame on the surface.
        if (playbackState == Player.STATE_READY || playbackState == Player.STATE_ENDED) endSeek()
        send()
    }

    override fun onIsPlayingChanged(isPlaying: Boolean) {
        send()
        handler.removeCallbacks(tick)
        if (isPlaying) handler.postDelayed(tick, PlayheadStart.CHECK_MS)
    }

    override fun onIsLoadingChanged(isLoading: Boolean) {
        if (isLoading && !exo.isPlaying) {
            handler.removeCallbacks(tick)
            handler.postDelayed(tick, TICK_MS)
        }
    }

    override fun onPositionDiscontinuity(
        oldPosition: Player.PositionInfo,
        newPosition: Player.PositionInfo,
        reason: Int,
    ) = send()

    override fun onVideoSizeChanged(videoSize: VideoSize) = send()

    override fun onRenderedFirstFrame() {
        if (!firstFrame) MpxPlayerTrace.mark("first-frame", id)
        firstFrame = true
        send()
    }

    override fun onPlayerError(error: PlaybackException) {
        // The whole throwable goes to the log: the snapshot carries one line
        // to Dart, and a failure seen only on a device needs its cause chain.
        Log.e(TAG, "player $id failed: ${error.errorCodeName}: ${error.message}", error)
        this.error = "${error.errorCodeName}: ${error.message}"
        failedCodec = failedCodecOf(error, exo.videoFormat?.sampleMimeType)
        send()
    }

    // --- Snapshot ----------------------------------------------------------

    private fun send() {
        if (disposed) return
        report(snapshot())
    }

    private fun movesNow() =
        start.moves(
            exo.isPlaying,
            exo.currentPosition,
            exo.playbackParameters.speed,
            SystemClock.elapsedRealtime(),
        )

    private fun snapshot(): NativePlayerSnapshot {
        val failed = error != null
        val state = exo.playbackState
        val phase =
            when {
                failed -> NativePlayerPhase.FAILED
                !prepared -> NativePlayerPhase.PREPARING
                state == Player.STATE_ENDED -> NativePlayerPhase.ENDED
                // Stalled while it could play; a paused player waiting for
                // bytes after a seek still shows its frame.
                state == Player.STATE_BUFFERING && exo.playWhenReady -> NativePlayerPhase.BUFFERING
                else -> NativePlayerPhase.READY
            }
        val format = exo.videoFormat
        var width: Long? = null
        var height: Long? = null
        var quarterTurns = 0L
        if (producer != null && format != null && format.width > 0 && format.height > 0) {
            val layout =
                PictureLayout.of(
                    format.width,
                    format.height,
                    format.rotationDegrees,
                    producerTurns = producer.handlesCropAndRotation(),
                    drawnUpright = chain != null,
                )
            width = layout.width.toLong()
            height = layout.height.toLong()
            quarterTurns = layout.quarterTurns.toLong()
            resizeSurface(layout.surfaceWidth, layout.surfaceHeight)
        }
        val duration = exo.duration
        val moves = movesNow()
        val positionUs = seeks.nextUs ?: (start.positionMs(exo.currentPosition) * 1000)
        return NativePlayerSnapshot(
            playerId = id,
            phase = phase,
            positionUs = positionUs,
            sampledAtUs = SystemClock.elapsedRealtimeNanos() / 1000,
            advancing = !failed && moves,
            quarterTurns = quarterTurns,
            firstFrameRendered = firstFrame && !failed,
            buffered =
                if (failed || !prepared) emptyList()
                else listOf(positionUs, maxOf(positionUs, exo.bufferedPosition * 1000)),
            seekId = seekId,
            soundOutput = soundOutput,
            durationUs = if (duration == C.TIME_UNSET || failed) null else duration * 1000,
            width = if (failed) null else width,
            height = if (failed) null else height,
            textureId = if (failed) null else producer?.id(),
            error = error,
            failedCodec = failedCodec,
            standingAtUs = if (failed) null else standing.atUs,
        )
    }

    private fun resizeSurface(width: Int, height: Int) {
        val producer = producer ?: return
        if (surfaceSize == width to height) return
        surfaceSize = width to height
        if (chain == null) {
            producer.setSize(width, height)
            return
        }
        // A decoder sizes its own buffers whatever the surface says; the chain
        // draws at the size the surface was made with. A new size makes the
        // zero-copy producer a new surface, so the old one is let go first.
        detachSurface("resize")
        producer.setSize(width, height)
        attachSurface("resize")
    }

    companion object {
        const val SCHEME = "mpx-hbc"
        private const val TAG = "mpx_player"
        private const val TICK_MS = 100L

        // How long after its release a frame is surely in the texture that is
        // drawn: two frames at 60 Hz. Told late, nothing is seen of it; told
        // early, the frame before would be.
        private const val TEXTURE_MS = 32L

        // Longer than a released frame needs to be told of.
        private const val SETTLE_MS = 80L
        private const val FAST_PITCH = 0.98f
        private const val START_BUFFER_MS = 100
        private const val RESTART_BUFFER_MS = 1000
    }
}
