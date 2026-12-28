package dev.mpx.capture

import android.Manifest
import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.ExportException
import dev.mpx.core.FrameLoopException
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import io.flutter.view.TextureRegistry
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.concurrent.thread

/**
 * Native side of mpx_capture: one method channel for commands, one event
 * channel for job progress. Every job event is a map with `job` and `type`
 * (see the Dart `CaptureChannel`). Events are sent on the main thread.
 */
class MpxCapturePlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private lateinit var context: Context
    private lateinit var textures: TextureRegistry
    private var activity: ActivityPluginBinding? = null
    private val permissionReplies = mutableListOf<MethodChannel.Result>()
    private val recorders = mutableMapOf<Int, RoundVideoRecorder>()

    // Every round recorder whose preview texture is still there.
    private val pictures = mutableSetOf<RoundVideoRecorder>()
    // One camera session per process (ADR 0011); a new open takes it over.
    private var camera: CameraSession? = null
    private val cameraWaiters = mutableListOf<() -> Unit>()
    private val microphoneWaiters = mutableListOf<() -> Unit>()
    // The recorder's own, apart from the camera's. One is open at a time.
    private val microphones = mutableMapOf<Int, Microphone>()
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())
    private val background: ExecutorService = Executors.newSingleThreadExecutor()
    // Media preparation runs two items at a time (ADR 0011).
    private val preparation: ExecutorService = Executors.newFixedThreadPool(2)
    private lateinit var transcoder: CaptureTranscoder

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        textures = binding.textureRegistry
        transcoder = CaptureTranscoder(context, background, ::emit)
        methods = MethodChannel(binding.binaryMessenger, "dev.mpx.capture/methods")
        methods.setMethodCallHandler(this)
        events = EventChannel(binding.binaryMessenger, "dev.mpx.capture/events")
        events.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        transcoder.cancelAll()
        recorders.values.toList().forEach { it.cancel() }
        recorders.clear()
        pictures.toList().forEach { it.release() }
        camera?.close()
        camera = null
        microphones.values.forEach { it.close {} }
        microphones.clear()
        background.shutdown()
        preparation.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
        // A request no activity can answer stays unanswered: deny it.
        permissionReplies.forEach { it.success(false) }
        permissionReplies.clear()
        cameraWaiters.toList().forEach { it() }
        cameraWaiters.clear()
        microphoneWaiters.toList().forEach { it() }
        microphoneWaiters.clear()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        val askedMicrophone = permissions.indexOf(Manifest.permission.RECORD_AUDIO)
        if (askedMicrophone >= 0 &&
            grantResults.getOrNull(askedMicrophone) != PackageManager.PERMISSION_GRANTED
        ) {
            CameraSession.microphoneRefused = true
        }
        val askedCamera = permissions.indexOf(Manifest.permission.CAMERA)
        if (askedCamera >= 0 &&
            grantResults.getOrNull(askedCamera) != PackageManager.PERMISSION_GRANTED
        ) {
            CameraSession.cameraRefused = true
        }
        if (requestCode == MICROPHONE_REQUEST) {
            microphoneWaiters.toList().forEach { it() }
            microphoneWaiters.clear()
            return true
        }
        if (requestCode == CAMERA_REQUEST) {
            cameraWaiters.toList().forEach { it() }
            cameraWaiters.clear()
            return true
        }
        if (requestCode != PERMISSION_REQUEST) return false
        val granted = RoundVideoRecorder.hasPermissions(context)
        permissionReplies.forEach { it.success(granted) }
        permissionReplies.clear()
        return true
    }

    private fun requestPermissions(result: MethodChannel.Result) {
        if (RoundVideoRecorder.hasPermissions(context)) return result.success(true)
        val host: Activity = activity?.activity ?: return result.success(false)
        permissionReplies += result
        if (permissionReplies.size > 1) return
        host.requestPermissions(
            arrayOf(Manifest.permission.CAMERA, Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST,
        )
    }

    private fun roundCameras(result: MethodChannel.Result) {
        // A thread of its own: the executors may be busy with a long video.
        thread(name = "mpx-round-cameras") {
            // A camera service that fails now tells nothing: null.
            val cameras = runCatching { RoundFacts.cameras(RoundFacts.lenses(context)) }.getOrNull()
            main.post { result.success(cameras) }
        }
    }

    private fun cameraAccess(): String = MicrophoneAccess.of(
        granted = CameraSession.hasCamera(context),
        refused = CameraSession.cameraRefused,
        canAskAgain = activity?.activity
            ?.shouldShowRequestPermissionRationale(Manifest.permission.CAMERA) ?: false,
    )

    // --- Camera session ---

    // The activity's requested orientation from before a hold, or null when
    // nothing holds the rotation.
    private var heldFrom: Int? = null

    // Holds the screen in its current rotation while a recording runs, or
    // lets it turn again. A tablet holds too: the recording draws the frames
    // the preview shows, so a turn would turn the rest of the file.
    private fun holdRotation(hold: Boolean) {
        val host = activity?.activity ?: return
        if (hold) {
            if (heldFrom != null) return
            heldFrom = host.requestedOrientation
            host.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LOCKED
        } else {
            val from = heldFrom ?: return
            heldFrom = null
            host.requestedOrientation = from
        }
    }

    /** Answers what [read] says of the microphone, asking for it first with [request]. */
    private fun microphone(request: Boolean, result: MethodChannel.Result, read: () -> String) {
        val access = read()
        if (!request || access == "granted") return result.success(access)
        val host: Activity = activity?.activity ?: return result.success(access)
        microphoneWaiters += { result.success(read()) }
        if (microphoneWaiters.size > 1) return
        host.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MICROPHONE_REQUEST)
    }

    // --- Voice ---

    private fun voiceAccess(): String = MicrophoneAccess.of(
        granted = CameraSession.hasMicrophone(context),
        refused = CameraSession.microphoneRefused,
        canAskAgain = activity?.activity
            ?.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO) ?: false,
    )

    private fun openMicrophone(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id") ?: return result.error("failed", "voiceOpen: missing id", null)
        // Of an app that was restarted under us, too.
        microphones.values.forEach { it.close {} }
        microphones.clear()
        lateinit var microphone: Microphone
        val source: () -> MicrophoneSource = {
            if (call.argument<Boolean>("silent") == true) {
                SilentMicrophone()
            } else {
                MicrophoneRecord(
                    context,
                    source = call.argument<String>("source") ?: "standard",
                    device = call.argument<String>("device"),
                    headset = call.argument<Boolean>("headset") ?: false,
                    onLost = { microphone.lose() },
                )
            }
        }
        microphone = Microphone(source) { event ->
            emit(
                when (event) {
                    is MicrophoneEvent.Sound ->
                        mapOf("job" to id, "type" to "sound", "samples" to event.samples)
                    MicrophoneEvent.Lost -> mapOf("job" to id, "type" to "lost")
                },
            )
        }
        microphones[id] = microphone
        microphone.open { error ->
            main.post {
                if (error == null) result.success(null) else result.error(error.code, error.message, null)
            }
        }
    }

    /** Asks for the camera (and the microphone with [audio]) when not yet granted, then runs [then]. */
    private fun askCamera(audio: Boolean, then: () -> Unit) {
        val wanted = buildList {
            if (!CameraSession.hasCamera(context)) add(Manifest.permission.CAMERA)
            if (audio && !CameraSession.hasMicrophone(context)) add(Manifest.permission.RECORD_AUDIO)
        }
        val host: Activity = activity?.activity ?: return then()
        if (wanted.isEmpty()) return then()
        cameraWaiters += then
        if (cameraWaiters.size > 1) return
        host.requestPermissions(wanted.toTypedArray(), CAMERA_REQUEST)
    }

    private fun openCamera(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("id") ?: return result.error("failed", "cameraOpen: missing id", null)
        val audio = call.argument<Boolean>("audio") ?: true
        takeCamera()
        askCamera(audio) {
            val session = CameraSession(
                context, id, textures, ::emit,
                facing = call.argument<String>("facing") ?: "back",
                frameRateCap = call.argument<Int>("frameRateCap"),
                audio = audio,
                holdRotation = ::holdRotation,
                window = { activity?.activity?.findViewById(android.R.id.content) },
            )
            camera = session
            session.open { opened -> result.success(opened) }
        }
    }

    private fun camera(call: MethodCall, result: MethodChannel.Result): CameraSession? {
        val session = camera
        if (session == null || session.id != call.argument<Int>("id")) {
            result.error("failed", "camera session closed", null)
            return null
        }
        return session
    }

    private fun onCamera(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "cameraOpen") return openCamera(call, result)
        if (call.method == "cameraClose") {
            if (camera?.id == call.argument<Int>("id")) {
                camera?.close()
                camera = null
            }
            return result.success(null)
        }
        val session = camera(call, result) ?: return
        fun reply(outcome: Result<Map<String, Any?>>) = outcome.fold(
            onSuccess = { result.success(it) },
            onFailure = { error ->
                val failure = error as? CaptureException ?: CaptureException.failed(error.message ?: "$error")
                result.error(failure.code, failure.message, null)
            },
        )
        when (call.method) {
            "cameraCap" -> session.setFrameRateCap(call.argument<Int>("fps")).also { result.success(null) }
            "cameraSwitch" -> result.success(session.switchCamera())
            "cameraFlash" -> session.setFlash(call.argument<String>("mode") ?: "off").also { result.success(null) }
            "cameraPrepareVideo" -> session.prepareVideo().also { result.success(null) }
            "cameraReleaseVideo" -> session.releaseVideo().also { result.success(null) }
            "cameraMicrophone" -> microphone(call.argument<Boolean>("request") ?: false, result) {
                CameraSession.microphoneAccess(context)
            }
            "cameraZoomFactor" -> session.setZoomFactor(call.argument<Double>("factor") ?: 1.0).also { result.success(null) }
            "cameraExposure" -> session.setExposure(call.argument<Double>("value") ?: 0.0).also { result.success(null) }
            "cameraFocus" -> session.focusAt(
                call.argument<Double>("x") ?: 0.5,
                call.argument<Double>("y") ?: 0.5,
            ).also { result.success(null) }
            "cameraPause" -> session.pause().also { result.success(null) }
            "cameraResume" -> session.resume().also { result.success(null) }
            "cameraPhoto" -> session.capturePhoto(
                call.argument<String>("output") ?: "",
                call.argument<Boolean>("mirrorFront") ?: false,
                ::reply,
            )
            "cameraRecordStart" -> session.startRecording(call.argument<String>("output") ?: "") { outcome ->
                outcome.fold(
                    onSuccess = { result.success(null) },
                    onFailure = { error -> result.error("failed", error.message, null) },
                )
            }
            "cameraRecordStop" -> session.stopRecording(::reply)
            else -> result.notImplemented()
        }
    }

    /**
     * One camera owner per process: whatever opens the camera next ends the
     * session (it turns closed) and any round video recording (it fails as
     * taken over, its file deleted).
     */
    private fun takeCamera() {
        camera?.let { previous ->
            previous.close()
            emit(mapOf("job" to previous.id, "type" to "camera", "state" to "closed"))
        }
        camera = null
        recorders.toList().forEach { (job, recorder) ->
            recorder.cancel {
                emit(CaptureException.failed("camera taken over").event(job))
            }
        }
        recorders.clear()
    }

    private fun startRound(call: MethodCall, result: MethodChannel.Result) {
        val config = try {
            RoundVideoConfig.from(call)
        } catch (error: CaptureException) {
            return result.error(error.code, error.message, null)
        }
        takeCamera()
        lateinit var recorder: RoundVideoRecorder
        recorder = RoundVideoRecorder(
            context, config, textures, ::emit,
            onFinish = { recorders.remove(config.job) },
            onRelease = { pictures.remove(recorder) },
        )
        pictures.add(recorder)
        recorders[config.job] = recorder
        recorder.start { outcome ->
            outcome.fold(
                onSuccess = { result.success(it) },
                onFailure = { error ->
                    val failure = error as? CaptureException
                        ?: CaptureException.failed(error.message ?: "$error")
                    result.error(failure.code, failure.message, null)
                },
            )
        }
    }

    /** Runs [work] on a preparation thread and answers on the main thread. */
    private fun prepare(result: MethodChannel.Result, work: () -> Map<String, Any?>) {
        preparation.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (error: CaptureException) {
                main.post { result.error(error.code, error.message, null) }
            } catch (error: Exception) {
                main.post { result.error("failed", error.message ?: "$error", null) }
            } catch (error: OutOfMemoryError) {
                main.post { result.error("failed", "out of memory", null) }
            }
        }
    }

    private fun <T> MethodCall.need(key: String): T =
        argument<T>(key) ?: throw CaptureException.failed("$method: missing $key")

    private fun recorder(call: MethodCall): RoundVideoRecorder? =
        call.argument<Int>("job")?.let { recorders[it] }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(event: Map<String, Any?>) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            sink?.success(event)
        } else {
            main.post { sink?.success(event) }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "probe" -> {
                val path = call.argument<String>("path")
                    ?: return result.error("failed", "probe needs a path", null)
                background.execute {
                    try {
                        val info = CaptureTranscoder.probe(path)
                        main.post { result.success(info) }
                    } catch (error: CaptureException) {
                        main.post { result.error(error.code, error.message, null) }
                    }
                }
            }
            "stillProbe" -> prepare(result) {
                StillCodec.probe(call.need("path"))
            }
            "stillEncode" -> prepare(result) {
                StillCodec.encode(
                    call.need("path"),
                    call.need("maxSide"),
                    call.need("quality"),
                    call.argument<String>("output"),
                )
            }
            "pixelsEncode" -> PixelCodec.handle(call, result, preparation)
            "videoThumbnail" -> prepare(result) {
                StillCodec.videoThumbnail(call.need("path"), call.need("maxSide"), call.need("quality"))
            }
            "compress" -> {
                try {
                    transcoder.enqueue(CompressionRequest.from(call))
                    result.success(null)
                } catch (error: CaptureException) {
                    result.error(error.code, error.message, null)
                }
            }
            "cancel" -> {
                val job = call.argument<Int>("job")
                if (job != null) transcoder.cancel(job)
                // The reply waits until the recording's file is deleted.
                val recorder = job?.let { recorders.remove(it) }
                if (recorder == null) result.success(null) else recorder.cancel { result.success(null) }
            }
            "permissions" -> requestPermissions(result)
            "roundAsks" -> result.success(
                activity != null && RoundFacts.asks(cameraAccess(), voiceAccess()),
            )
            "roundCameras" -> roundCameras(result)
            "cameraOpen", "cameraClose", "cameraCap", "cameraSwitch", "cameraFlash",
            "cameraZoomFactor", "cameraExposure", "cameraFocus", "cameraMicrophone",
            "cameraPrepareVideo", "cameraReleaseVideo",
            "cameraPause", "cameraResume", "cameraPhoto", "cameraRecordStart",
            "cameraRecordStop" -> onCamera(call, result)
            "voiceAccess" ->
                microphone(call.argument<Boolean>("request") ?: false, result, ::voiceAccess)
            "voiceDevices" -> background.execute {
                val devices = MicrophoneRecord.devices(context)
                main.post { result.success(devices) }
            }
            "voiceOpen" -> openMicrophone(call, result)
            "voiceClose" -> {
                val microphone = microphones.remove(call.argument<Int>("id"))
                if (microphone == null) {
                    result.success(null)
                } else {
                    microphone.close { main.post { result.success(null) } }
                }
            }
            "roundStart" -> startRound(call, result)
            "roundPause" -> {
                recorder(call)?.pause()
                result.success(null)
            }
            "roundResume" -> {
                recorder(call)?.resume()
                result.success(null)
            }
            "roundSwitchCamera" -> {
                val recorder = recorder(call) ?: return result.success(null)
                recorder.switchCamera { result.success(it) }
            }
            "roundTorch" -> {
                val recorder = recorder(call) ?: return result.success(false)
                recorder.setTorch(call.argument<Boolean>("on") == true) { result.success(it) }
            }
            "roundZoom" -> {
                recorder(call)?.setZoom(
                    call.argument<Number>("ratio")?.toFloat() ?: 1f,
                    call.argument<Number>("overMs")?.toLong() ?: 0,
                )
                result.success(null)
            }
            "roundStop" -> {
                recorder(call)?.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}

private const val PERMISSION_REQUEST = 0x6d70
private const val CAMERA_REQUEST = 0x6d71
private const val MICROPHONE_REQUEST = 0x6d72

/** An error that crosses the channel; [code] picks the Dart exception. */
class CaptureException(val code: String, override val message: String) : Exception(message) {
    fun event(job: Int): Map<String, Any?> =
        mapOf("job" to job, "type" to "error", "code" to code, "message" to message)

    companion object {
        fun failed(message: String) = CaptureException("failed", message)
        fun missingFile() = CaptureException("missingFile", "a file of the edits is gone")
        fun permission(message: String) = CaptureException("permission", message)

        /** What [error] is to Dart: its own code when one of ours is behind it. */
        @OptIn(UnstableApi::class)
        fun of(error: Throwable): CaptureException {
            // Media3 wraps what stopped an effect more than once.
            for (cause in generateSequence(error) { it.cause }.take(8)) {
                if (cause is CaptureException) return cause
                if (cause is FrameLoopException) {
                    return CaptureException("damagedFile", cause.message!!)
                }
                if (cause is ExportException &&
                    cause.errorCode == ExportException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
                ) {
                    return CaptureException("unsupported", cause.message ?: "$cause")
                }
            }
            return failed(error.message ?: "$error")
        }
    }
}
