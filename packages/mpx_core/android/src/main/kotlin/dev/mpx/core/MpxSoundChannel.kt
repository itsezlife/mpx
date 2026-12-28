package dev.mpx.core

import android.content.Context
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

/**
 * The hand as `AndroidSoundHands` in Dart speaks to it. One hand works at a
 * time, the one opened last.
 *
 * Called on the main thread; what it tells and answers is given there.
 */
internal class MpxSoundChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.sound").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private var id = 0
    private var hand: MpxSoundHand? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val caller = call.argument<Int>("hand") ?: 0
        val hand = hand.takeIf { caller == id }
        when (call.method) {
            "open" -> {
                open(caller)
                result.success(null)
            }
            "close" -> {
                if (hand != null) close()
                result.success(null)
            }
            "arm" -> {
                // Small numbers come as Int, others as Long.
                val pauses = call.argument<Map<String, List<Number>>>("pauses").orEmpty()
                hand?.arm(pauses.mapValues { (_, ids) -> ids.map(Number::toLong) })
                result.success(null)
            }
            "apply" -> if (hand == null) {
                result.success(false)
            } else {
                hand.apply(setup(call), call.argument<Boolean>("near") ?: false) { given ->
                    main.post { result.success(given) }
                }
            }
            else -> result.notImplemented()
        }
    }

    /** The engine goes away. */
    fun detach() {
        channel.setMethodCallHandler(null)
        close()
    }

    private fun open(caller: Int) {
        close()
        id = caller
        // Two, so that an event is taken while a call waits for the system.
        val calls = HandlerThread("dev.mpx.sound").apply { start() }
        val events = HandlerThread("dev.mpx.sound.events").apply { start() }
        val system = MpxAndroidSound(context, Handler(events.looper)) {
            calls.quitSafely()
            events.quitSafely()
        }
        val handler = Handler(calls.looper)
        // On the main thread only for the hop to Dart; what an event sets off
        // here is done by then.
        hand = MpxSoundHand(system, Executor(handler::post)) { signal ->
            main.post { if (id == caller) tell(caller, signal) }
        }
    }

    private fun tell(caller: Int, signal: MpxSoundSignal) {
        val (method, arguments) = when (signal) {
            is MpxSoundSignal.Began ->
                "event" to mapOf("event" to signal.event, "began" to true, "paused" to signal.paused)
            is MpxSoundSignal.Ended ->
                "event" to mapOf("event" to signal.event, "began" to false, "paused" to emptyList<Long>())
            is MpxSoundSignal.Near -> "near" to mapOf("on" to signal.near)
            is MpxSoundSignal.Headset -> "headset" to mapOf("on" to signal.connected)
            is MpxSoundSignal.Failed -> "failed" to mapOf(
                "step" to signal.step,
                "error" to signal.error.toString(),
                "stack" to signal.error.stackTraceToString(),
            )
        }
        channel.invokeMethod(method, arguments + ("hand" to caller))
    }

    private fun close() {
        hand?.close()
        hand = null
        id = 0
    }

    private fun setup(call: MethodCall): MpxSoundSetup? {
        if (call.argument<Boolean>("active") != true) return null
        return MpxSoundSetup(
            focus = call.argument<String>("focus") ?: "none",
            usage = call.argument<String>("usage") ?: "media",
            content = call.argument<String>("content") ?: "speech",
            devices = call.argument<List<String>>("devices").orEmpty(),
            deviceId = call.argument<String>("deviceId"),
        )
    }
}
