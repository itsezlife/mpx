package dev.mpx.cues

import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.Process
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Native side of mpx_cues: one method channel, which `CueChannel` in Dart
 * describes. Haptics are played on the thread they are asked on, so none waits
 * for a sample that is being read.
 */
class MpxCuesPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var channel: MethodChannel
    private lateinit var thread: HandlerThread
    private lateinit var samples: MpxSamples
    private lateinit var haptics: MpxHaptics
    private lateinit var ringer: MpxRingerWatch

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.mpx.cues")
        thread = HandlerThread("dev.mpx.cues", Process.THREAD_PRIORITY_AUDIO).apply { start() }
        val handler = Handler(thread.looper)
        val queue = object : MpxCueQueue {
            override fun post(work: () -> Unit) {
                handler.post(work)
            }

            override fun after(milliseconds: Long, work: () -> Unit) {
                handler.postDelayed(work, milliseconds)
            }
        }
        samples = MpxSamples(MpxSystemSamples(context), queue)
        haptics = MpxHaptics(MpxSystemMotor(context))
        ringer = MpxRingerWatch(context) { channel.invokeMethod("ringer", describe(it)) }
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        ringer.stop()
        samples.detach()
        // What is due by now is still done.
        thread.quitSafely()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val answer = { value: Any? ->
            main.post { result.success(value) }
            Unit
        }
        when (call.method) {
            "open" -> samples.open(
                call.argument<ByteArray>("file")!!,
                MpxSampleSetup(
                    pooledAs = call.argument<Int>("pooledAs")!!,
                    preparedAs = call.argument<Int>("preparedAs")!!,
                    streams = call.argument<Int>("streams")!!,
                    largestPooled = call.argument<Number>("largestPooled")!!.toLong(),
                ),
                answer,
            )
            "play" -> samples.play(
                sample = call.argument<Int>("sample")!!,
                voice = call.argument<Int>("voice")!!,
                volume = call.argument<Double>("volume")!!.toFloat(),
                usage = call.argument<Int>("usage")!!,
                ended = answer,
            )
            else -> {
                when (call.method) {
                    "close" -> samples.close(call.arguments as Int)
                    "stop" -> samples.stop(call.arguments as Int)
                    "haptic" -> haptics.play(figure(call), MpxHapticTier.valueOf(call.argument<String>("highest")!!))
                    "hapticPattern" ->
                        haptics.playPattern(call.argument("timings")!!, call.argument("amplitudes")!!)
                    "watchRinger" -> {
                        ringer.start()
                        return result.success(describe(ringer.now))
                    }
                    "leaveRinger" -> ringer.stop()
                    else -> return result.notImplemented()
                }
                result.success(null)
            }
        }
    }

    private fun describe(ringer: MpxRinger) = mapOf("mode" to ringer.mode, "quiet" to ringer.isQuiet)

    private fun figure(call: MethodCall) = MpxHapticFigure(
        primitives = call.argument<List<Map<String, Any>>>("primitives")!!.map {
            MpxHapticTouch(it["primitive"] as String, (it["scale"] as Double).toFloat(), it["after"] as Int)
        },
        predefined = call.argument<String>("predefined"),
        timings = call.argument<List<Int>>("timings")!!,
        amplitudes = call.argument<List<Int>>("amplitudes")!!,
        pulse = call.argument<Number>("pulse")!!.toLong(),
    )
}
