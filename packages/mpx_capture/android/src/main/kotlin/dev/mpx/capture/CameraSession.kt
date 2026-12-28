package dev.mpx.capture

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import android.util.Range
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.core.UseCase
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.Executor

/**
 * One live camera for the Dart `CameraSession`: CameraX Preview into a
 * [CameraPipe], whose GL thread draws the frames into a Flutter surface
 * producer and, while recording, into a video encoder (so recording never
 * changes the camera's session); ImageCapture for photos; bound to a
 * lifecycle of its own. Pause moves the lifecycle to CREATED (the camera
 * closes, the use cases stay bound); resume moves it back to STARTED.
 *
 * Every call and callback runs on the main thread. Events go out as
 * `{job: id, type: camera, ...}` maps (the Dart `CaptureChannel`).
 */
class CameraSession(
    private val context: Context,
    val id: Int,
    textures: TextureRegistry,
    private val emit: (Map<String, Any?>) -> Unit,
    private var facing: String,
    private var frameRateCap: Int?,
    private val audio: Boolean,
    // Holds the screen in its current rotation (true) or lets it turn again
    // (false): a recording keeps the orientation it started in.
    private val holdRotation: (Boolean) -> Unit = {},
    // The view the interface is drawn in: its layout passes tell a turn
    // first, and its shape goes out with every turn.
    window: () -> android.view.View? = { null },
) : LifecycleOwner {
    private val main = Handler(Looper.getMainLooper())
    private val executor: Executor = ContextCompat.getMainExecutor(context)
    private val lifecycleRegistry = LifecycleRegistry(this)
    override val lifecycle: Lifecycle get() = lifecycleRegistry

    private val producer = textures.createSurfaceProducer()
    private var provider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var preview: Preview? = null
    private var imageCapture: ImageCapture? = null
    private var recording = false
    private val pipe = CameraPipe(
        producer,
        onSize = { width, height ->
            if (!closed) {
                previewWidth = width
                previewHeight = height
                reportOpen()
            }
        },
        // The front camera's frames come mirrored: flipped back across the
        // upright picture (down the drawn frame when it lies on its side).
        unmirror = { pipeFlip() },
    )

    // The axis the pipe flips the front camera's frames across: 0 none, 1
    // across (x), 2 down (y).
    private fun pipeFlip() = if (facing != "front") 0 else if (quarterTurns % 2 != 0) 2 else 1

    // The display's rotation, followed for the whole session: the preview's
    // target rotation takes every turn, the 180-degree ones too (no
    // configuration change tells of those). Set once at bind, it would keep
    // the rotation the camera opened in.
    private val display = DisplayRotation(context, window) { if (!closed) turn() }

    // The rotation last given to the use cases.
    private var targetRotation = -1

    // A turn of the interface, heard in the layout pass that gives it its
    // new size (or from the display): the use cases take the rotation, and
    // the preview's turn goes out at once, worked out from the display, so
    // Dart has it in the frame of that size. The camera's transformation
    // info that follows only confirms it.
    private fun turn() {
        val rotation = display.rotation
        if (rotation != targetRotation) {
            targetRotation = rotation
            trace("display rotation $rotation")
            preview?.targetRotation = rotation
            if (device.rotation == null) imageCapture?.targetRotation = rotation
        }
        // Until the camera's first transformation info the matrix's turns
        // are not known: the info sets the turn then.
        if (transformKnown) {
            quarterTurns = PreviewTurns.of(sensorDegrees, rotation, facing == "front", matrixTurns())
        }
        emitStateIfChanged()
    }

    // How the device is held: a photo's orientation, the display's until
    // the first reading.
    private val device = DeviceRotation(context) { rotation ->
        if (!closed) imageCapture?.targetRotation = rotation
    }

    // How far the device is held past that quarter, for a photo's level angle.
    private val tilt = DeviceTilt(context)

    private fun photoRotation() = device.rotation ?: display.rotation

    // The camera's transformation: what turns the drawn frame upright.
    private var rotationDegrees = 0
    private var cameraTransform = false
    // Whether [cameraTransform] is the bound camera's (its transformation
    // info has come).
    private var transformKnown = false
    private var sensorDegrees = 0

    // Quarter turns the SurfaceTexture's matrix applies (a camera that writes
    // its orientation into the buffer).
    private fun matrixTurns() = if (cameraTransform) sensorDegrees / 90 else 0
    private var flash = "off"
    private var quarterTurns = 0

    // Set by a switch until the new camera's first frame, which Dart hears
    // as `firstFrame`: until then the texture holds the old camera's frames.
    @Volatile private var awaitingFirstFrame = false

    // Completed captures still to see before the frames count as back: the
    // first completes before its frame reaches the texture.
    @Volatile private var capturesToWait = 0
    private var previewWidth = 0
    private var previewHeight = 0
    private var opened: ((Map<String, Any?>) -> Unit)? = null
    private var closed = false

    init {
        lifecycleRegistry.currentState = Lifecycle.State.CREATED
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() {
                // The engine made a new surface (the app came back): the
                // pipe draws into it.
                trace("surface available")
                if (!closed) pipe.attachPreview()
            }

            override fun onSurfaceCleanup() {
                trace("surface cleanup")
                pipe.detachPreview()
            }
        })
    }

    private fun awaitFrames() {
        capturesToWait = 3
        awaitingFirstFrame = true
    }

    // The session's lifecycle in logcat, tag `mpx.capture`.
    private fun trace(what: String) = android.util.Log.d("mpx.capture", "session $id $what")

    // --- Controls ---

    fun open(done: (Map<String, Any?>) -> Unit) {
        trace("open")
        if (!hasCamera(context)) return done(mapOf("state" to "denied"))
        opened = done
        display.start()
        device.start()
        tilt.start()
        lifecycleRegistry.currentState = Lifecycle.State.STARTED
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            if (closed) return@addListener
            try {
                provider = future.get()
                bind()
            } catch (error: Exception) {
                failOpen()
            }
        }, executor)
        main.postDelayed({ if (opened != null) failOpen() }, 5000)
    }

    fun setFrameRateCap(fps: Int?) {
        trace("cap $fps")
        frameRateCap = fps
        applyFrameRate()
    }

    fun switchCamera(): String {
        val provider = provider ?: return facing
        val next = if (facing == "front") "back" else "front"
        if (!provider.hasCamera(selector(next))) return facing
        facing = next
        // A new camera starts at its own 1x.
        zoomRatio = 1f
        awaitFrames()
        bind()
        return facing
    }

    // The zoom ratio (1 = the main camera's own view); kept across rebinds
    // of the same camera.
    private var zoomRatio = 1f

    private fun zoomRange(): Pair<Float, Float> {
        val state = camera?.cameraInfo?.zoomState?.value ?: return 1f to 1f
        return state.minZoomRatio to state.maxZoomRatio
    }

    /** Zooms to the ratio [value], clamped to the camera's range. */
    fun setZoomFactor(value: Double) {
        val (min, max) = zoomRange()
        zoomRatio = value.toFloat().coerceIn(min, max)
        camera?.cameraControl?.setZoomRatio(zoomRatio)
    }

    /**
     * Sets the exposure compensation from -1 (darkest) to 1 (brightest)
     * over the camera's range; nothing where the camera has none.
     */
    fun setExposure(value: Double) {
        val camera = camera ?: return
        val state = camera.cameraInfo.exposureState
        if (!state.isExposureCompensationSupported) return
        val range = state.exposureCompensationRange
        val v = value.coerceIn(-1.0, 1.0)
        val index = if (v >= 0) Math.round(v * range.upper).toInt() else Math.round(-v * range.lower).toInt()
        camera.cameraControl.setExposureCompensationIndex(index)
    }

    // Preset ratios: the wide lens when the camera reaches below 1x, 1x, and
    // 2x when it reaches that far.
    private fun lenses(min: Float, max: Float): List<Double> = buildList {
        if (min < 0.95f) add(Math.round(min * 10) / 10.0)
        add(1.0)
        if (max >= 2f) add(2.0)
    }

    /**
     * Focuses and meters at ([x], [y]) of the preview as shown, 0 to 1 from
     * its top left; the focus holds until the next one.
     */
    fun focusAt(x: Double, y: Double) {
        val camera = camera ?: return
        // The preview shows the drawn frame turned and, for the front
        // camera, mirrored; the camera meters on its own frames, which the
        // pipe flips back for the front camera.
        var (fx, fy) = PreviewPoint.toFrame(x, y, quarterTurns, mirrored = facing == "front")
        when (pipeFlip()) {
            1 -> fx = 1 - fx
            2 -> fy = 1 - fy
        }
        val point = androidx.camera.core.SurfaceOrientedMeteringPointFactory(1f, 1f)
            .createPoint(fx.toFloat(), fy.toFloat())
        camera.cameraControl.startFocusAndMetering(
            androidx.camera.core.FocusMeteringAction.Builder(point).disableAutoCancel().build(),
        )
    }

    fun setFlash(mode: String) {
        flash = mode
        imageCapture?.flashMode = when (mode) {
            "on" -> ImageCapture.FLASH_MODE_ON
            "auto" -> ImageCapture.FLASH_MODE_AUTO
            else -> ImageCapture.FLASH_MODE_OFF
        }
    }

    fun pause() {
        trace("pause")
        tilt.stop()
        if (!closed) lifecycleRegistry.currentState = Lifecycle.State.CREATED
    }

    fun resume() {
        trace("resume")
        awaitFrames()
        if (closed) return
        tilt.start()
        lifecycleRegistry.currentState = Lifecycle.State.STARTED
    }

    fun capturePhoto(output: String, mirrorFront: Boolean, done: (Result<Map<String, Any?>>) -> Unit) {
        val capture = imageCapture
            ?: return done(Result.failure(CaptureException.failed("camera not available")))
        val file = File(output).apply { delete() }
        val mirrored = mirrorFront && facing == "front"
        // Both read now, with the rotation the photo takes.
        val held = tilt.up?.let { up ->
            mapOf(
                "up" to up,
                "upTurns" to DeviceRotation.quarterTurns(capture.targetRotation),
                "facesUser" to (facing == "front" && !mirrored),
            )
        } ?: emptyMap()
        capture.takePicture(
            ImageCapture.OutputFileOptions.Builder(file)
                // Saved as the preview shows it: the flip lands in the EXIF
                // orientation with the rotation.
                .setMetadata(
                    ImageCapture.Metadata().apply {
                        isReversedHorizontal = mirrored
                    },
                )
                .build(),
            executor,
            object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(result: ImageCapture.OutputFileResults) {
                    done(
                        runCatching {
                            val facts = StillCodec.probe(output)
                            mapOf(
                                "path" to output,
                                "size" to file.length(),
                                "width" to facts["width"],
                                "height" to facts["height"],
                            ) + held
                        },
                    )
                }

                override fun onError(error: ImageCaptureException) {
                    file.delete()
                    done(Result.failure(CaptureException.failed(error.message ?: "photo failed")))
                }
            },
        )
    }

    /**
     * Starts recording the preview's frames into [output]: H.264 at the
     * preview's size (3.5 Mbit/s from 720 lines up, 1.8 below) and AAC from
     * the microphone when allowed, turned upright by its orientation hint.
     */
    fun startRecording(output: String, done: (Result<Unit>) -> Unit) {
        if (recording) return done(Result.failure(CaptureException.failed("already recording")))
        if (closed || previewWidth == 0) {
            return done(Result.failure(CaptureException.failed("camera not available")))
        }
        trace("record")
        recording = true
        holdRotation(true)
        val bitrate = if (minOf(previewWidth, previewHeight) >= 720) 3_500_000 else 1_800_000
        if (flash == "on") camera?.cameraControl?.enableTorch(true)
        pipe.startRecording(
            output,
            bitrate,
            audio && hasMicrophone(context),
            quarterTurns * 90,
        ) { result ->
            if (result.isFailure) {
                recording = false
                holdRotation(false)
                camera?.cameraControl?.enableTorch(false)
            }
            done(result)
        }
    }

    fun stopRecording(done: (Result<Map<String, Any?>>) -> Unit) {
        if (!recording) return done(Result.failure(CaptureException.failed("not recording")))
        trace("record stop")
        pipe.stopRecording { result ->
            recording = false
            holdRotation(false)
            camera?.cameraControl?.enableTorch(false)
            done(result.mapCatching { (path, durationUs) -> videoFacts(path, durationUs) })
        }
    }

    fun close() {
        trace("close")
        if (closed) return
        closed = true
        if (recording) holdRotation(false)
        recording = false
        opened = null
        display.stop()
        device.stop()
        tilt.stop()
        provider?.unbind(*listOfNotNull<UseCase>(preview, imageCapture).toTypedArray())
        lifecycleRegistry.currentState = Lifecycle.State.DESTROYED
        pipe.release()
        producer.release()
    }

    // --- Binding ---

    private fun selector(facing: String) =
        if (facing == "front") CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA

    private fun bind() {
        trace("bind $facing")
        val provider = provider ?: return
        if (!provider.hasCamera(selector(facing))) {
            facing = if (facing == "front") "back" else "front"
            if (!provider.hasCamera(selector(facing))) return failOpen()
        }
        provider.unbind(*listOfNotNull<UseCase>(preview, imageCapture).toTypedArray())
        transformKnown = false
        targetRotation = display.rotation
        val preview = previewBuilder().setTargetRotation(targetRotation).build().also { this.preview = it }
        val imageCapture = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .setResolutionSelector(photoResolution())
            .setTargetRotation(photoRotation())
            .build()
            .also { this.imageCapture = it }
        preview.setSurfaceProvider(pipe.executor, ::provideSurface)
        // Preview and photos: a recording draws the preview's frames into
        // its encoder, so no video use case ever joins the session.
        camera = try {
            provider.bindToLifecycle(this, selector(facing), preview, imageCapture)
        } catch (error: Exception) {
            return failOpen()
        }
        sensorDegrees = camera?.cameraInfo?.sensorRotationDegrees ?: 0
        setFlash(flash)
        setZoomFactor(zoomRatio.toDouble())
        applyFrameRate()
        emitState()
    }

    /** Nothing to set up: a recording takes the running frames. */
    fun prepareVideo() {}

    fun releaseVideo() {}

    // A preview whose first completed capture after a switch tells Dart the
    // new camera's frames have started.
    @SuppressLint("UnsafeOptInUsageError")
    // The screen's shape decides the frames': 4:3 on a screen within 0.1 of
    // 4:3, 16:9 otherwise, so a photo has the full-screen preview's shape.
    private fun aspect(): Int {
        val metrics = context.resources.displayMetrics
        val long = maxOf(metrics.widthPixels, metrics.heightPixels).toFloat()
        val short = minOf(metrics.widthPixels, metrics.heightPixels).toFloat()
        return if (short > 0 && kotlin.math.abs(long / short - 4f / 3f) < 0.1f) {
            androidx.camera.core.AspectRatio.RATIO_4_3
        } else {
            androidx.camera.core.AspectRatio.RATIO_16_9
        }
    }

    private fun resolution(width: Int, height: Int) =
        androidx.camera.core.resolutionselector.ResolutionSelector.Builder()
            .setAspectRatioStrategy(
                androidx.camera.core.resolutionselector.AspectRatioStrategy(
                    aspect(),
                    androidx.camera.core.resolutionselector.AspectRatioStrategy.FALLBACK_RULE_AUTO,
                ),
            )
            .setResolutionStrategy(
                androidx.camera.core.resolutionselector.ResolutionStrategy(
                    android.util.Size(width, height),
                    androidx.camera.core.resolutionselector.ResolutionStrategy
                        .FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER,
                ),
            )
            .build()

    private fun fourByThree() = aspect() == androidx.camera.core.AspectRatio.RATIO_4_3

    // Preview frames: 1280 wide, at the screen's shape.
    private fun previewResolution() =
        if (fourByThree()) resolution(1280, 960) else resolution(1280, 720)

    // Photos: up to 1920 x 1080 (1440 high at 4:3) from the back camera,
    // 1280 x 720 from the front.
    private fun photoResolution() = when {
        facing == "front" -> resolution(1280, 720)
        fourByThree() -> resolution(1920, 1440)
        else -> resolution(1920, 1080)
    }

    private fun previewBuilder(): Preview.Builder {
        val builder = Preview.Builder().setResolutionSelector(previewResolution())
        Camera2Interop.Extender(builder).setSessionCaptureCallback(
            object : CameraCaptureSession.CaptureCallback() {
                override fun onCaptureCompleted(
                    session: CameraCaptureSession,
                    request: CaptureRequest,
                    result: TotalCaptureResult,
                ) {
                    if (!awaitingFirstFrame) return
                    if (--capturesToWait > 0) return
                    awaitingFirstFrame = false
                    main.post {
                        if (closed || opened != null || previewWidth == 0) return@post
                        emit(
                            state("available") +
                                mapOf("job" to id, "type" to "camera", "firstFrame" to true),
                        )
                    }
                }
            },
        )
        return builder
    }

    // On the pipe's GL thread: the camera draws into the pipe.
    private fun provideSurface(request: androidx.camera.core.SurfaceRequest) {
        trace("surface request ${request.resolution}")
        request.setTransformationInfoListener(executor) { info ->
            rotationDegrees = info.rotationDegrees
            cameraTransform = info.hasCameraTransform()
            transformKnown = true
            quarterTurns = ((rotationDegrees - matrixTurns() * 90 + 360) % 360) / 90
            emitStateIfChanged()
        }
        pipe.provide(request) { matrixTurns() }
    }

    // The first size of the pipe's frames opens the session; a later one
    // (a switch) tells Dart.
    private fun reportOpen() {
        val waiting = opened
        if (waiting != null) {
            opened = null
            val state = state("available")
            sentTurns = quarterTurns
            sentLandscape = state["interfaceLandscape"] as Boolean?
            waiting(state)
        } else {
            emitState()
        }
    }

    // Camera2 interop is marked experimental; it is the one way to change the
    // frame-rate range of a bound camera without a rebind (a restart).
    @SuppressLint("UnsafeOptInUsageError")
    private fun applyFrameRate() {
        val camera = camera ?: return
        val control = Camera2CameraControl.from(camera.cameraControl)
        val cap = frameRateCap
        if (cap == null) {
            control.clearCaptureRequestOptions()
            return
        }
        val ranges = Camera2CameraInfo.from(camera.cameraInfo)
            .getCameraCharacteristic(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?: return
        // The highest top at or under the cap, then the widest such range.
        val range = ranges.filter { it.upper <= cap }
            .sortedWith(compareByDescending<Range<Int>> { it.upper }.thenBy { it.lower })
            .firstOrNull() ?: return
        control.setCaptureRequestOptions(
            CaptureRequestOptions.Builder()
                .setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, range)
                .build(),
        )
    }

    // --- Recording ---

    // The first frame as a small JPEG beside the video (320 on its long
    // side), upright: what a thumbnail of the recording shows. Null when the
    // frame cannot be read.
    private fun poster(retriever: MediaMetadataRetriever, path: String): String? = try {
        val frame = retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
        if (frame == null) {
            null
        } else {
            val scale = 320f / maxOf(frame.width, frame.height)
            val small = if (scale < 1f) {
                android.graphics.Bitmap.createScaledBitmap(
                    frame,
                    maxOf(1, (frame.width * scale).toInt()),
                    maxOf(1, (frame.height * scale).toInt()),
                    true,
                )
            } else {
                frame
            }
            val file = File("$path.poster.jpg")
            file.outputStream().use { small.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, it) }
            if (small !== frame) small.recycle()
            frame.recycle()
            file.path
        }
    } catch (error: Exception) {
        null
    }

    private fun videoFacts(path: String, durationUs: Long): Map<String, Any?> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toInt() ?: 0
            val height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toInt() ?: 0
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toInt() ?: 0
            val turned = rotation % 180 != 0
            return mapOf(
                "path" to path,
                "size" to File(path).length(),
                "width" to maxOf(1, if (turned) height else width),
                "height" to maxOf(1, if (turned) width else height),
                "durationUs" to durationUs,
                "poster" to poster(retriever, path),
            )
        } finally {
            retriever.release()
        }
    }

    // --- State ---

    private fun state(name: String): Map<String, Any?> = mapOf(
        "state" to name,
        "textureId" to producer.id(),
        "previewWidth" to previewWidth,
        "previewHeight" to previewHeight,
        "quarterTurns" to quarterTurns,
        "interfaceLandscape" to display.landscape,
        "facing" to facing,
        "hasFlash" to (camera?.cameraInfo?.hasFlashUnit() ?: false),
        "canSwitch" to canSwitch(),
        "microphone" to microphoneAccess(context),
    ) + zoomFacts()

    private fun zoomFacts(): Map<String, Any?> {
        val (min, max) = zoomRange()
        return mapOf(
            "minZoom" to min.toDouble(),
            "maxZoom" to max.toDouble(),
            "zoomFactor" to zoomRatio.coerceIn(min, max).toDouble(),
            "lenses" to lenses(min, max),
            "hasExposure" to (camera?.cameraInfo?.exposureState?.isExposureCompensationSupported ?: false),
        )
    }

    private fun canSwitch(): Boolean {
        val provider = provider ?: return false
        return provider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA) &&
            provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)
    }

    // The turn and shape Dart last heard.
    private var sentTurns = -1
    private var sentLandscape: Boolean? = null

    private fun emitState() {
        if (closed || opened != null || previewWidth == 0) return
        val state = state("available")
        sentTurns = quarterTurns
        sentLandscape = state["interfaceLandscape"] as Boolean?
        emit(state + mapOf("job" to id, "type" to "camera"))
    }

    // Tells Dart when the turn or the interface's shape changed since it
    // last heard: a resize without a turn (a window resized in split
    // screen) still carries the shape the turn belongs to.
    private fun emitStateIfChanged() {
        if (quarterTurns != sentTurns || display.landscape != sentLandscape) emitState()
    }

    private fun failOpen() {
        val waiting = opened ?: return emit(mapOf("job" to id, "type" to "camera", "state" to "failed"))
        opened = null
        waiting(mapOf("state" to "failed"))
    }

    companion object {
        fun hasCamera(context: Context) =
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                PackageManager.PERMISSION_GRANTED

        fun hasMicrophone(context: Context) =
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED

        /** Set when the user refused the microphone since the app started. */
        @Volatile var microphoneRefused = false

        /** Set when the user refused the camera since the app started. */
        @Volatile var cameraRefused = false

        /** "granted", "denied" (refused since the app started) or "notDetermined". */
        fun microphoneAccess(context: Context) = when {
            hasMicrophone(context) -> "granted"
            microphoneRefused -> "denied"
            else -> "notDetermined"
        }
    }
}
