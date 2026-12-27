package dev.mpx.capture

import android.Manifest
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaRecorder
import android.opengl.EGLSurface
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Range
import android.util.Size
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.CameraState
import androidx.camera.core.ConcurrentCamera.SingleCameraConfig
import androidx.camera.core.Preview
import androidx.camera.core.UseCaseGroup
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.Observer
import io.flutter.plugin.common.MethodCall
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executor
import kotlin.math.roundToInt

/** One round video as the Dart side configured it. */
internal class RoundVideoConfig(
    val job: Int,
    val output: String,
    val side: Int,
    val videoBitrate: Int,
    val frameRate: Int,
    val audioBitrate: Int,
    val maxDurationUs: Long,
    val camera: String,
    val mirrorsFront: Boolean,
    val holdsPictureMs: Long,
    val longestBlackMs: Long,
    val change: RoundChangeLook,
) {
    companion object {
        fun from(call: MethodCall): RoundVideoConfig {
            fun <T> need(key: String): T =
                call.argument<T>(key) ?: throw CaptureException.failed("roundStart: missing $key")
            return RoundVideoConfig(
                job = need("job"),
                output = need("output"),
                side = need("side"),
                videoBitrate = need("videoBitrate"),
                frameRate = maxOf(1, need<Int>("frameRate")),
                audioBitrate = need("audioBitrate"),
                maxDurationUs = need<Number>("maxDurationUs").toLong(),
                camera = call.argument<String>("camera") ?: "front",
                mirrorsFront = need("mirrorsFront"),
                holdsPictureMs = need<Number>("holdsPictureMs").toLong(),
                longestBlackMs = need<Number>("longestBlackMs").toLong(),
                change = RoundChangeLook(
                    keepsBothOpen = need("keepsBothOpen"),
                    blur = need<Number>("changeBlur").toFloat(),
                    shortestRevealMs = need("shortestRevealMs"),
                    longestRevealMs = need("longestRevealMs"),
                    mixShare = need<Number>("mixShare").toFloat(),
                ),
            )
        }
    }
}

/**
 * Records one round video message: CameraX preview frames into our GL stage,
 * which draws the upright centre square into a MediaCodec H.264 encoder and
 * into the Flutter preview texture; the microphone goes through AudioRecord
 * into an AAC encoder; MediaMuxer writes the MP4.
 *
 * Where the device can, both cameras are open and a change takes the other's
 * next frame. Elsewhere the other one is opened at the change, and the file
 * gets the frames of a [RoundSwitch] until it is there; the preview keeps the
 * last frame meanwhile.
 *
 * Threads: CameraX binding on the main thread; frames, the video encoder and
 * the end of the recording on the GL thread; audio on its own thread. Paused
 * time is cut out by shifting later timestamps back by the pause.
 */
internal class RoundVideoRecorder(
    private val context: Context,
    private val config: RoundVideoConfig,
    private val textures: TextureRegistry,
    private val emit: (Map<String, Any?>) -> Unit,
    private val onFinish: () -> Unit,
    private val onRelease: () -> Unit,
) : LifecycleOwner {
    /** A change to the camera [to], until its picture is whole. GL thread. */
    private class Change(var to: String, val from: String, val startNs: Long) {
        /** What the file shows between the two; null while both are open. */
        var bridge: RoundSwitch? = null
        var waitedMs = 0
        var drawnFrames = 0
        var hasTurnedBack = false
        val hasArrived get() = bridge?.hasNewFrame == true
    }

    /** What one of two open cameras lives by, to be closed alone. Main thread. */
    private class CameraLife : LifecycleOwner {
        val registry = LifecycleRegistry(this).apply { currentState = Lifecycle.State.STARTED }
        override val lifecycle: Lifecycle get() = registry

        /** Whether its camera is being closed: a zoom waits for that. */
        var isClosing = false
    }

    private val main = Handler(Looper.getMainLooper())
    private val glThread = HandlerThread("mpx-round-gl").apply { start() }
    private val gl = Handler(glThread.looper)
    private val glExecutor = Executor { gl.post(it) }
    private val lifecycleRegistry = LifecycleRegistry(this)
    override val lifecycle: Lifecycle get() = lifecycleRegistry

    private val previewSide = maxOf(config.side, 480)
    private val producer = textures.createSurfaceProducer().apply { setSize(previewSide, previewSide) }
    private val openedNs = RoundCameraInput.nowNs()

    // GL thread state.
    private lateinit var stage: GlStage

    /** Null where the device could not make it: a change is a cut then. */
    private var between: RoundSwitchStage? = null
    private val inputs = mutableMapOf<String, RoundCameraInput>()
    private var change: Change? = null
    private val timeline = RoundTimeline()
    private val switchTimes = context.getSharedPreferences("mpx_round", Context.MODE_PRIVATE).let { kept ->
        RoundSwitchTimes({ kept.getString(it, null) }, { key, value -> kept.edit().putString(key, value).apply() })
    }
    private var firstPicture: Bitmap? = null
    private var encoderSurface: EGLSurface? = null
    private var previewSurface: EGLSurface? = null
    private lateinit var videoEncoder: MediaCodec
    private lateinit var writer: Mp4Writer
    private var started: ((Result<Map<String, Any?>>) -> Unit)? = null
    private var lastReportNs = 0L

    // Main thread state.
    private var cameraProvider: ProcessCameraProvider? = null
    private var cameras: Map<String, Camera> = emptyMap()
    private var isReleased = false

    /** The lives of two open cameras, by facing; empty while there is one. */
    private var lives: Map<String, CameraLife> = emptyMap()
    private var zoom = 1f
    private var zoomMotion: ValueAnimator? = null

    /** Answers the change under way. */
    private var changed: ((Map<String, Any?>) -> Unit)? = null

    // Shared between threads.
    @Volatile private var facing = config.camera
    @Volatile private var bothOpen = false
    @Volatile private var paused = false
    @Volatile private var pausedAtNs = 0L
    @Volatile private var offsetNs = 0L
    @Volatile private var startNs = -1L
    @Volatile private var positionUs = 0L
    @Volatile private var stopping = false
    @Volatile private var finished = false
    @Volatile private var cancelled = false
    private var audio: AudioPump? = null

    // --- Controls (main thread) ---

    fun start(done: (Result<Map<String, Any?>>) -> Unit) {
        if (!hasPermissions(context)) {
            return done(Result.failure(CaptureException.permission("camera or microphone not allowed")))
        }
        lifecycleRegistry.currentState = Lifecycle.State.STARTED
        gl.post {
            try {
                setUpGl()
                started = done
            } catch (error: Exception) {
                fail(error)
                main.post { done(Result.failure(CaptureException.failed(error.message ?: "$error"))) }
                return@post
            }
            main.post { open() }
            gl.postDelayed({
                val waiting = started ?: return@postDelayed
                started = null
                fail(CaptureException.failed("the camera sent no frames"), report = false)
                main.post { waiting(Result.failure(CaptureException.failed("the camera sent no frames"))) }
            }, NO_FRAMES_MS)
        }
    }

    fun pause() {
        if (finished || paused) return
        pausedAtNs = RoundCameraInput.nowNs()
        paused = true
        lightOut()
        setZoom(1f)
    }

    fun resume() {
        if (finished || !paused) return
        if (startNs >= 0) offsetNs += RoundCameraInput.nowNs() - pausedAtNs
        paused = false
    }

    /** [done] is told the camera once its first frame is shown. */
    fun switchCamera(done: (Map<String, Any?>) -> Unit) {
        val provider = cameraProvider
        val next = other(facing)
        if (finished || stopping || changed != null || provider?.hasCamera(selector(next)) != true) {
            return done(cameraFacts())
        }
        changed = done
        lightOut()
        setZoom(1f)
        gl.post { begin(next) }
    }

    /** [done] is told whether the light of the camera is on now. */
    fun setTorch(on: Boolean, done: (Boolean) -> Unit) {
        val camera = cameras[facing]
        if (finished || stopping || paused || changed != null || camera?.cameraInfo?.hasFlashUnit() != true) {
            return done(false)
        }
        val turned = camera.cameraControl.enableTorch(on)
        turned.addListener(
            { done(on && runCatching { turned.get() }.isSuccess) },
            ContextCompat.getMainExecutor(context),
        )
    }

    /**
     * Goes to [ratio], in [overMs]. Some devices break down over a zoom while a
     * second camera is open, so the first one closes that and waits for it.
     */
    fun setZoom(ratio: Float, overMs: Long = 0) {
        zoomMotion?.cancel()
        zoomMotion = null
        if (finished) return
        if (overMs <= 0) return applyZoom(ratio)
        zoomMotion = ValueAnimator.ofFloat(zoom, ratio).apply {
            duration = overMs
            addUpdateListener { applyZoom(it.animatedValue as Float) }
            start()
        }
    }

    private fun applyZoom(ratio: Float) {
        zoom = ratio.coerceIn(1f, largestZoom())
        val standby = lives[other(facing)]
        if (standby == null) {
            cameras[facing]?.cameraControl?.setZoomRatio(zoom)
        } else if (zoom > 1f && !standby.isClosing) {
            close(standby)
        }
    }

    private fun largestZoom() = maxOf(1f, cameras[facing]?.cameraInfo?.zoomState?.value?.maxZoomRatio ?: 1f)

    private fun close(standby: CameraLife) {
        standby.isClosing = true
        bothOpen = false
        val state = cameras[other(facing)]?.cameraInfo?.cameraState
        lateinit var observer: Observer<CameraState>
        val closed = Runnable {
            state?.removeObserver(observer)
            if (standby !in lives.values) return@Runnable
            lives = lives.filterValues { it !== standby }
            applyZoom(zoom)
        }
        observer = Observer { if (it.type == CameraState.Type.CLOSED) closed.run() }
        standby.registry.currentState = Lifecycle.State.DESTROYED
        state?.observeForever(observer)
        main.postDelayed(closed, CLOSING_MS)
    }

    fun stop() {
        lightOut()
        gl.post { finish() }
    }

    /** Stops and deletes the file; [done] runs on the main thread once it is gone. */
    fun cancel(done: () -> Unit = {}) {
        if (finished) return done()
        cancelled = true
        gl.post {
            teardown()
            File(config.output).delete()
            main.post(done)
        }
    }

    /** Lets the preview texture go, which keeps its last frame until then. */
    fun release() {
        if (isReleased) return
        isReleased = true
        // The engine may be gone, and its textures with it.
        runCatching { producer.release() }
        onRelease()
    }

    // --- Camera (main thread) ---

    private fun other(facing: String) = if (facing == "front") "back" else "front"

    private fun selector(facing: String) =
        if (facing == "front") CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA

    private fun cameraFacts() = mapOf(
        "camera" to facing,
        "hasTorch" to (cameras[facing]?.cameraInfo?.hasFlashUnit() == true),
        "largestZoom" to largestZoom().toDouble(),
    )

    private fun lightOut() {
        cameras[facing]?.takeIf { it.cameraInfo.hasFlashUnit() }?.cameraControl?.enableTorch(false)
    }

    private fun open() {
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            if (finished) return@addListener
            try {
                val provider = future.get()
                cameraProvider = provider
                if (!provider.hasCamera(selector(facing))) facing = other(facing)
                provider.unbindAll()
                if (!opensBoth(provider) || !bindBoth(provider)) bind(provider, facing)
            } catch (error: Exception) {
                gl.post { fail(error) }
            }
        }, ContextCompat.getMainExecutor(context))
    }

    private fun opensBoth(provider: ProcessCameraProvider): Boolean {
        if (!config.change.keepsBothOpen || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        if (!provider.hasCamera(selector("front")) || !provider.hasCamera(selector("back"))) return false
        return runCatching {
            fun id(facing: String) = Camera2CameraInfo.from(provider.getCameraInfo(selector(facing))).cameraId
            RoundFacts.opensBoth(
                sdk = Build.VERSION.SDK_INT,
                socMaker = if (Build.VERSION.SDK_INT >= 31) Build.SOC_MANUFACTURER else null,
                hardware = Build.HARDWARE,
                front = id("front"),
                back = id("back"),
                together = provider.availableConcurrentCameraInfos
                    .map { set -> set.map { Camera2CameraInfo.from(it).cameraId }.toSet() }
                    .toSet(),
                frameRate = config.frameRate,
            )
        }.getOrDefault(false)
    }

    private fun bindBoth(provider: ProcessCameraProvider): Boolean = try {
        val order = listOf(facing, other(facing))
        val news = order.map(::input)
        val owners = order.associateWith { CameraLife() }
        val bound = provider.bindToLifecycle(
            news.map { input ->
                SingleCameraConfig(
                    selector(input.facing),
                    UseCaseGroup.Builder().addUseCase(preview(input)).build(),
                    owners.getValue(input.facing),
                )
            },
        ).cameras
        cameras = news.associate { input ->
            val camera = bound.first { it.cameraInfo.lensFacing == lens(input.facing) }
            input.sensorDegrees = camera.cameraInfo.sensorRotationDegrees
            input.facing to camera
        }
        lives = owners
        bothOpen = true
        true
    } catch (error: Exception) {
        // It said it could: one at a time then.
        provider.unbindAll()
        false
    }

    private fun bind(provider: ProcessCameraProvider, facing: String) {
        val input = input(facing)
        val camera = provider.bindToLifecycle(this, selector(facing), preview(input))
        input.sensorDegrees = camera.cameraInfo.sensorRotationDegrees
        cameras = mapOf(facing to camera)
        lives.values.forEach { it.registry.currentState = Lifecycle.State.DESTROYED }
        lives = emptyMap()
        zoom = 1f
        bothOpen = false
    }

    private fun lens(facing: String) =
        if (facing == "front") CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK

    private fun input(facing: String) =
        RoundCameraInput(facing, stage, config.mirrorsFront, RoundOpening(config.longestBlackMs), ::onFrame)

    private fun preview(input: RoundCameraInput): Preview = Preview.Builder()
        .setResolutionSelector(
            ResolutionSelector.Builder()
                .setResolutionStrategy(
                    ResolutionStrategy(
                        Size(640, 480),
                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                    ),
                )
                .build(),
        )
        .setTargetFrameRate(Range(config.frameRate, config.frameRate))
        .build()
        .apply {
            setSurfaceProvider(glExecutor) { request ->
                if (finished) {
                    request.willNotProvideSurface()
                } else {
                    inputs[input.facing] = input
                    input.provide(request, gl, glExecutor) { finished }
                }
            }
        }

    // --- GL thread ---

    private fun setUpGl() {
        File(config.output).delete()
        stage = GlStage()
        between = runCatching { RoundSwitchStage(stage, config.side) }.getOrNull()
        writer = Mp4Writer(config.output)
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, config.side, config.side).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, config.videoBitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, config.frameRate)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        videoEncoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        videoEncoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        encoderSurface = stage.windowSurface(videoEncoder.createInputSurface())
        videoEncoder.start()
        audio = AudioPump().also { it.start() }
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                if (!finished) gl.post { attachPreview() }
            }

            override fun onSurfaceCleanup() {
                if (!finished) gl.post { detachPreview() }
            }
        })
        attachPreview()
    }

    private fun attachPreview() {
        if (finished) return
        detachPreview()
        previewSurface = stage.windowSurface(producer.surface)
    }

    private fun detachPreview() {
        previewSurface?.let { stage.releaseSurface(it) }
        previewSurface = null
    }

    private fun onFrame(input: RoundCameraInput) {
        // The other open camera, or one that was closed.
        if (finished || inputs[input.facing] !== input) return
        val change = change
        // Also the other one's before anyone asks for it: it is open by then.
        if (!input.isOpen { between?.isBlack(input::paint) == true }) return
        when {
            change != null && input.facing == change.to -> arrive(change, input)
            // Until the other is there; once it opens alone this one is over.
            change?.bridge == null && input.facing == facing -> {
                show(input)
                encode(input.timeNs, input)
            }
        }
    }

    private fun show(input: RoundCameraInput) {
        previewSurface?.let {
            stage.makeCurrent(it)
            input.paint(previewSide)
            stage.present(it, null)
        }
        val done = started ?: return
        started = null
        val tookMs = (RoundCameraInput.nowNs() - openedNs) / 1_000_000
        val blackMs = input.blackMs
        main.post {
            emit(
                mapOf(
                    "job" to config.job, "type" to "roundOpened", "camera" to facing,
                    "bothOpen" to bothOpen, "tookMs" to tookMs, "blackMs" to blackMs,
                    "largestZoom" to largestZoom().toDouble(),
                ),
            )
            done(
                Result.success(
                    cameraFacts() + mapOf(
                        "textureId" to producer.id(),
                        "previewWidth" to previewSide,
                        "previewHeight" to previewSide,
                    ),
                ),
            )
        }
    }

    private fun encode(timeNs: Long, input: RoundCameraInput) = encode(timeNs) { target, ptsNs ->
        if (firstPicture == null) {
            firstPicture = between?.let { runCatching { it.read(input::paint) }.getOrNull() }
        }
        stage.makeCurrent(target)
        input.paint(config.side)
        stage.present(target, ptsNs)
    }

    /** Gives the file a frame of [timeNs], drawn by [draw]; it may be the last. */
    private fun encode(timeNs: Long, draw: (target: EGLSurface, ptsNs: Long) -> Unit) {
        val target = encoderSurface ?: return
        if (paused || stopping) return
        if (!timeline.hasStarted) {
            timeline.start(timeNs)
            startNs = timeNs
        }
        val ptsNs = timeline.place(timeNs, offsetNs) ?: return
        draw(target, ptsNs)
        drain(videoEncoder, video = true, endOfStream = false)
        positionUs = ptsNs / 1000
        report()
        if (positionUs >= config.maxDurationUs) finish()
    }

    // --- The change of the camera (GL thread) ---

    private fun begin(next: String) {
        if (finished || stopping) return answer()
        val begun = Change(next, facing, RoundCameraInput.nowNs())
        change = begun
        timeline.watch()
        if (!bothOpen) return reopen(begun)
        gl.postDelayed({
            // It is open and gives nothing: alone it may.
            if (change === begun && !finished) reopen(begun)
        }, SILENT_MS)
    }

    /** Opens the camera of [change] alone, with the last picture until then. */
    private fun reopen(change: Change) {
        val bridge = RoundSwitch(
            config.change, config.side, switchTimes.expectedMs(change.to), RoundCameraInput.nowNs(),
        )
        change.bridge = bridge
        // Read before its camera takes the texture away.
        inputs[facing]?.takeIf { it.hasFrame }?.let { last -> between?.holdOld(last::paint) }
        tick(change)
        bindAlone(change)
    }

    private fun bindAlone(change: Change) {
        val to = change.to
        main.post {
            val provider = cameraProvider
            if (finished || provider == null) return@post
            try {
                provider.unbindAll()
                bind(provider, to)
            } catch (error: Exception) {
                gl.post { turnBack(change, error) }
            }
        }
        gl.postDelayed({
            if (change.to == to) turnBack(change, CaptureException.failed("the camera sent no frames"))
        }, NO_FRAMES_MS)
    }

    /** The other camera does not open: back to the one that did. */
    private fun turnBack(change: Change, error: Exception) {
        if (finished || this.change !== change || change.hasArrived) return
        if (change.hasTurnedBack) return fail(error)
        change.hasTurnedBack = true
        change.to = change.from
        bindAlone(change)
    }

    /** A frame of the camera the [change] goes to. */
    private fun arrive(change: Change, input: RoundCameraInput) {
        val bridge = change.bridge
        val isFirst = facing != change.to || (bridge != null && !bridge.hasNewFrame)
        facing = change.to
        show(input)
        if (isFirst) {
            val nowNs = RoundCameraInput.nowNs()
            change.waitedMs = ((nowNs - change.startNs) / 1e6).roundToInt()
            if (bridge != null) {
                val opened = bridge.see(nowNs)
                if (!change.hasTurnedBack) switchTimes.add(change.to, opened)
            }
            answer()
        }
        val between = between
        if (bridge == null || between == null) {
            encode(input.timeNs, input)
            return end(change)
        }
        between.holdNew(input::paint)
        bridge(change, bridge, between, input.timeNs)
        if (this.change === change && !finished) again(change, bridge)
    }

    /** Frames of the file's own while no camera gives one. */
    private fun tick(change: Change) {
        val bridge = change.bridge ?: return
        val between = between ?: return
        if (finished || this.change !== change) return
        change.drawnFrames++
        bridge(change, bridge, between, RoundCameraInput.nowNs())
        if (this.change === change && !finished) again(change, bridge)
    }

    private fun again(change: Change, bridge: RoundSwitch) {
        gl.removeCallbacksAndMessages(TICK)
        gl.postAtTime({ tick(change) }, TICK, SystemClock.uptimeMillis() + bridge.nextInMs(RoundCameraInput.nowNs()))
    }

    private fun bridge(change: Change, bridge: RoundSwitch, between: RoundSwitchStage, timeNs: Long) {
        val frame = bridge.at(RoundCameraInput.nowNs())
        encode(timeNs) { target, ptsNs -> between.draw(target, frame, ptsNs) }
        if (frame.isOver && !finished) end(change)
    }

    private fun end(change: Change) {
        if (this.change !== change) return
        this.change = null
        gl.removeCallbacksAndMessages(TICK)
        emit(
            mapOf(
                "job" to config.job, "type" to "roundChanged", "camera" to facing,
                "path" to if (change.bridge == null) "both" else "next",
                "waitedMs" to change.waitedMs,
                "blackMs" to (inputs[facing]?.blackMs ?: 0),
                "drawnFrames" to change.drawnFrames,
                "longestGapMs" to (timeline.longestGapNs / 1e6).roundToInt(),
            ),
        )
    }

    /** Answers the change that was asked for, if one still waits. */
    private fun answer() {
        main.post {
            val done = changed ?: return@post
            changed = null
            done(cameraFacts())
        }
    }

    // --- The end (GL thread) ---

    private fun report() {
        val now = System.nanoTime()
        if (now - lastReportNs < 100_000_000L) return
        lastReportNs = now
        emit(
            mapOf(
                "job" to config.job,
                "type" to "progress",
                "bytes" to File(config.output).length(),
                "positionUs" to positionUs,
                "fraction" to fraction(),
            ),
        )
    }

    private fun fraction(): Double =
        if (config.maxDurationUs > 0) minOf(1.0, positionUs.toDouble() / config.maxDurationUs) else 0.0

    private fun finish() {
        if (stopping || finished || cancelled) return
        stopping = true
        try {
            videoEncoder.signalEndOfInputStream()
            drain(videoEncoder, video = true, endOfStream = true)
            audio?.finish()
            val written = writer.finish()
            val cover = firstPicture?.let(::jpegOf)
            teardown()
            if (!written) throw CaptureException.failed("nothing was recorded")
            emit(
                mapOf(
                    "job" to config.job,
                    "type" to "done",
                    "path" to config.output,
                    "size" to File(config.output).length(),
                    "durationUs" to positionUs,
                    "width" to config.side,
                    "height" to config.side,
                    // MediaMuxer patches the media box size in the head on stop.
                    "headerRewritten" to true,
                    "reencoded" to true,
                    "fraction" to fraction(),
                    "cover" to cover,
                ),
            )
        } catch (error: Exception) {
            fail(error)
        }
    }

    private fun fail(error: Exception, report: Boolean = true) {
        if (finished) return
        teardown()
        File(config.output).delete()
        if (report) {
            val failure = error as? CaptureException ?: CaptureException.failed(error.message ?: "$error")
            emit(failure.event(config.job))
        }
    }

    private fun teardown() {
        if (finished) return
        finished = true
        change = null
        audio?.cancel()
        answer()
        main.post {
            zoomMotion?.cancel()
            cameraProvider?.unbindAll()
            lifecycleRegistry.currentState = Lifecycle.State.DESTROYED
            lives.values.forEach { it.registry.currentState = Lifecycle.State.DESTROYED }
        }
        main.postDelayed(::release, config.holdsPictureMs)
        runCatching { videoEncoder.stop() }
        runCatching { videoEncoder.release() }
        runCatching { writer.finish() }
        if (::stage.isInitialized) {
            detachPreview()
            encoderSurface?.let { stage.releaseSurface(it) }
            encoderSurface = null
            inputs.values.forEach { it.release() }
            inputs.clear()
            stage.release()
        }
        glThread.quitSafely()
        main.post(onFinish)
    }

    private fun jpegOf(picture: Bitmap): ByteArray =
        ByteArrayOutputStream().also { picture.compress(Bitmap.CompressFormat.JPEG, 87, it) }.toByteArray()

    private fun drain(codec: MediaCodec, video: Boolean, endOfStream: Boolean) {
        val info = MediaCodec.BufferInfo()
        var waits = 0
        while (true) {
            val index = codec.dequeueOutputBuffer(info, if (endOfStream) 10_000 else 0)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream || ++waits > 200) return
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> writer.addTrack(video, codec.outputFormat)
                index >= 0 -> {
                    val buffer = codec.getOutputBuffer(index)
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                    if (buffer != null && info.size > 0) {
                        buffer.position(info.offset)
                        buffer.limit(info.offset + info.size)
                        writer.write(video, buffer, info)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }

    // --- Audio ---

    /** Microphone PCM into an AAC encoder, on its own thread. */
    private inner class AudioPump {
        private val sampleRate = 48_000
        private val chunk = 2048
        private val encoder: MediaCodec
        private val record: AudioRecord
        private val thread = Thread(::run, "mpx-round-audio")
        @Volatile private var ending = false
        @Volatile private var aborted = false
        private var lastPtsUs = -1L

        init {
            val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, config.audioBitrate)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, chunk * 2)
            }
            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            val minimum = AudioRecord.getMinBufferSize(
                sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            record = newRecord(maxOf(minimum, chunk * 4))
        }

        @SuppressLint("MissingPermission") // Checked in start().
        private fun newRecord(bufferSize: Int) = AudioRecord(
            MediaRecorder.AudioSource.MIC, sampleRate, AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT, bufferSize,
        )

        fun start() {
            encoder.start()
            record.startRecording()
            thread.start()
        }

        /** Ends the stream and waits until its last sample is written. */
        fun finish() {
            ending = true
            thread.join(3000)
        }

        fun cancel() {
            aborted = true
            ending = true
            if (Thread.currentThread() !== thread) thread.join(1000)
        }

        private fun run() {
            val pcm = ByteArray(chunk)
            try {
                while (!ending) {
                    val read = record.read(pcm, 0, chunk)
                    if (read <= 0) continue
                    val nowNs = RoundCameraInput.nowNs()
                    if (paused || startNs < 0) continue
                    val durationUs = read / 2 * 1_000_000L / sampleRate
                    var ptsUs = (nowNs - startNs - offsetNs) / 1000 - durationUs
                    if (ptsUs < 0) continue
                    if (ptsUs <= lastPtsUs) ptsUs = lastPtsUs + 1
                    lastPtsUs = ptsUs
                    queue(pcm, read, ptsUs, 0)
                    drain(encoder, video = false, endOfStream = false)
                }
                if (!aborted) {
                    queue(ByteArray(0), 0, maxOf(lastPtsUs + 1, 0), MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    drain(encoder, video = false, endOfStream = true)
                }
            } catch (error: Exception) {
                // A failing microphone ends the audio track; the video goes on.
            } finally {
                runCatching { record.stop() }
                record.release()
                runCatching { encoder.stop() }
                encoder.release()
            }
        }

        private fun queue(pcm: ByteArray, size: Int, ptsUs: Long, flags: Int) {
            val index = encoder.dequeueInputBuffer(10_000)
            if (index < 0) return
            val input = encoder.getInputBuffer(index) ?: return
            input.clear()
            input.put(pcm, 0, size)
            encoder.queueInputBuffer(index, 0, size, ptsUs, flags)
        }
    }

    companion object {
        /** A camera that gives nothing for this long does not. */
        private const val NO_FRAMES_MS = 5000L

        /** The same for one that is open already. */
        private const val SILENT_MS = 2000L

        /** A camera that does not say so is closed after this. */
        private const val CLOSING_MS = 1000L
        private val TICK = Any()

        fun hasPermissions(context: Context): Boolean =
            listOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO).all {
                ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
            }
    }
}

/**
 * MediaMuxer that starts once both tracks are known, holding samples that
 * arrive earlier. Called from the GL and the audio thread.
 */
internal class Mp4Writer(path: String, orientationHint: Int = 0) {
    private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4).apply {
        if (orientationHint != 0) setOrientationHint(orientationHint)
    }
    private var videoTrack = -1
    private var audioTrack = -1
    private var started = false
    private var closed = false
    private val pending = mutableListOf<Triple<Boolean, ByteBuffer, MediaCodec.BufferInfo>>()

    @Synchronized
    fun addTrack(video: Boolean, format: MediaFormat) {
        if (started || closed) return
        if (video) videoTrack = muxer.addTrack(format) else audioTrack = muxer.addTrack(format)
        if (videoTrack >= 0 && audioTrack >= 0) {
            muxer.start()
            started = true
            for ((isVideo, buffer, info) in pending) {
                muxer.writeSampleData(if (isVideo) videoTrack else audioTrack, buffer, info)
            }
            pending.clear()
        }
    }

    @Synchronized
    fun write(video: Boolean, buffer: ByteBuffer, info: MediaCodec.BufferInfo) {
        if (closed) return
        if (started) {
            muxer.writeSampleData(if (video) videoTrack else audioTrack, buffer, info)
            return
        }
        val copy = ByteBuffer.allocateDirect(info.size).put(buffer).apply { flip() }
        val copiedInfo = MediaCodec.BufferInfo().apply { set(0, info.size, info.presentationTimeUs, info.flags) }
        pending += Triple(video, copy, copiedInfo)
    }

    /** Stops the muxer; true when a file with samples was written. */
    @Synchronized
    fun finish(): Boolean {
        if (closed) return false
        closed = true
        // Video without audio (no microphone samples): start with one track.
        if (!started && videoTrack >= 0 && pending.isNotEmpty()) {
            muxer.start()
            started = true
            for ((isVideo, buffer, info) in pending) {
                if (isVideo) muxer.writeSampleData(videoTrack, buffer, info)
            }
            pending.clear()
        }
        val written = started && runCatching { muxer.stop() }.isSuccess
        runCatching { muxer.release() }
        return written
    }
}
