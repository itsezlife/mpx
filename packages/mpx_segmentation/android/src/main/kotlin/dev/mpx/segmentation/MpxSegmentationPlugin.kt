package dev.mpx.segmentation

import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentationResult
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Native side of mpx_segmentation (the Dart `PlatformSubjectSegmenter`): one
 * method channel, and one event channel with the model's download, 0 to 1.
 */
class MpxSegmentationPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {
    private lateinit var methods: MethodChannel
    private lateinit var progress: EventChannel
    private lateinit var model: SegmentationModel
    private var sink: EventChannel.EventSink? = null
    private val main = Handler(Looper.getMainLooper())

    // One run at a time. Never shut down: a run that ends after the engine is
    // gone still needs a thread to free its pixels on. The thread itself goes
    // when idle.
    private val background = ThreadPoolExecutor(1, 1, 10, TimeUnit.SECONDS, LinkedBlockingQueue())
        .apply { allowCoreThreadTimeOut(true) }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context: Context = binding.applicationContext
        model = SegmentationModel(context, ::client) { sink?.success(it) }
        methods = MethodChannel(binding.binaryMessenger, "dev.mpx.segmentation/methods")
        methods.setMethodCallHandler(this)
        progress = EventChannel(binding.binaryMessenger, "dev.mpx.segmentation/progress")
        progress.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        progress.setStreamHandler(null)
        sink = null
        model.close()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "prepare" -> model.prepare { result.success(it.wire) }
            "segment" -> segment(call, result)
            else -> result.notImplemented()
        }
    }

    // Masks alone: the subjects' bitmaps would be cut without the caller's
    // softened edge, and cost four times as much.
    private fun client(): SubjectSegmenter = SubjectSegmentation.getClient(
        SubjectSegmenterOptions.Builder()
            .enableMultipleSubjects(
                SubjectSegmenterOptions.SubjectResultOptions.Builder()
                    .enableConfidenceMask()
                    .build(),
            )
            .build(),
    )

    private fun segment(call: MethodCall, result: MethodChannel.Result) {
        val width = call.argument<Int>("width")
        val height = call.argument<Int>("height")
        val rgba = call.argument<ByteArray>("rgba")
        if (width == null || height == null || rgba == null) {
            return result.error("failed", "segment: missing pixels", null)
        }
        background.execute {
            var bitmap: Bitmap? = null
            var segmenter: SubjectSegmenter? = null
            fun end(reply: MethodChannel.Result.() -> Unit) {
                segmenter?.close()
                bitmap?.recycle()
                main.post { result.reply() }
            }
            try {
                val pixels = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                bitmap = pixels
                // The bitmap's memory is RGBA, premultiplied: as the pixels came.
                pixels.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
                // A client for each run: a still is cut once, and a client
                // kept for the next one would keep the model in memory.
                val running = client()
                segmenter = running
                running.process(InputImage.fromBitmap(pixels, 0)).addOnCompleteListener(background) { task ->
                    val answer = runCatching {
                        task.exception?.let { throw it }
                        subjects(task.result)
                    }
                    answer.fold(
                        onSuccess = { end { success(it) } },
                        onFailure = { end { error(codeOf(it), it.message, null) } },
                    )
                }
            } catch (error: Exception) {
                end { error(codeOf(error), error.message, null) }
            } catch (error: OutOfMemoryError) {
                end { error(codeOf(error), error.message, null) }
            }
        }
    }

    private fun subjects(found: SubjectSegmentationResult): List<Map<String, Any>> =
        found.subjects.mapNotNull { subject ->
            val mask = subject.confidenceMask ?: return@mapNotNull null
            mapOf(
                "left" to subject.startX,
                "top" to subject.startY,
                "width" to subject.width,
                "height" to subject.height,
                "coverage" to SubjectMask.coverage(mask, subject.width * subject.height),
            )
        }

    private fun codeOf(error: Throwable): String = when {
        error is OutOfMemoryError -> "memory"
        // The model is not there (yet, or no more): Dart prepares again.
        error is MlKitException && error.errorCode == MlKitException.UNAVAILABLE -> "unavailable"
        else -> "failed"
    }
}
