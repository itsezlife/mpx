package dev.mpx.core

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The sensors at the ear as `PlatformEarSensors` in Dart speaks to them. The
 * one opened last reads. Everything is on the main thread.
 */
internal class MpxEarChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.ear").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private var id = 0
    private var ear: MpxEar? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val caller = call.argument<Int>("ear") ?: 0
        when (call.method) {
            "open" -> result.success(open(caller))
            "sense" -> {
                val wanted = MpxEarSense(
                    near = call.argument<Boolean>("near") ?: false,
                    motionEvery = call.argument<Int>("motionEvery"),
                    turnsScreenOff = call.argument<Boolean>("turnsScreenOff") ?: false,
                )
                try {
                    if (caller == id) ear?.sense(wanted)
                    result.success(null)
                } catch (error: SecurityException) {
                    result.error("refused", error.message, null)
                }
            }
            "close" -> {
                if (caller == id) close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The engine goes away. */
    fun detach() {
        channel.setMethodCallHandler(null)
        close()
    }

    private fun open(caller: Int): Map<String, Boolean> {
        close()
        id = caller
        val system = MpxAndroidEar(context, main) { kind, at, values ->
            if (id == caller) {
                channel.invokeMethod(
                    "read",
                    mapOf("ear" to caller, "kind" to kind, "at" to at, "values" to values),
                )
            }
        }
        ear = MpxEar(system)
        return mapOf("near" to system.hasDistance, "motion" to system.hasMotion)
    }

    private fun close() {
        ear?.close()
        ear = null
        id = 0
    }
}
