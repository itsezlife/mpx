package dev.mpx.player

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.SettableFuture
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * The platform's side of `AndroidNowPlayingSurface`, one per Flutter engine. The
 * surface attached last has the entry.
 */
@UnstableApi
internal class NowPlayingChannel(context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, PluginRegistry.NewIntentListener {
    /** One surface of this engine. */
    private inner class Surface(val id: Int, override val browsers: Set<String>?) :
        NowPlayingOwner {
        override fun send(command: String, value: Any?): ListenableFuture<*> {
            val done = SettableFuture.create<Unit>()
            val answer =
                object : MethodChannel.Result {
                    override fun success(result: Any?) = Unit.also { done.set(it) }

                    override fun error(code: String, message: String?, details: Any?) = success(null)

                    override fun notImplemented() = success(null)
                }
            channel.invokeMethod(
                "command",
                mapOf("surface" to id, "name" to command, "value" to value),
                answer,
            )
            // The session shows nothing new while it waits: a busy Dart must not
            // hold it for good.
            main.postDelayed({ done.set(Unit) }, PATIENCE_MS)
            return done
        }

        override fun ask(method: String, arguments: Map<String, Any?>): ListenableFuture<Any?> {
            val done = SettableFuture.create<Any?>()
            channel.invokeMethod(
                method,
                arguments + ("surface" to id),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = Unit.also { done.set(result) }

                    override fun error(code: String, message: String?, details: Any?) =
                        Unit.also { done.setException(IllegalStateException(message)) }

                    override fun notImplemented() = error("", "the surface is over", null)
                },
            )
            // A source may ask a server.
            main.postDelayed(
                { done.setException(IllegalStateException("no answer")) },
                LIBRARY_PATIENCE_MS,
            )
            return done
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "dev.mpx.now_playing")
    private val entry = MpxNowPlaying.of(context)
    private var surface: Surface? = null
    private var binding: ActivityPluginBinding? = null
    private var keepsScreenOn = false

    init {
        channel.setMethodCallHandler(this)
    }

    /** The engine goes: nothing is left to tell of its player. */
    fun close() {
        channel.setMethodCallHandler(null)
        end()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<Int>("surface")!!
        when (call.method) {
            "open" -> {
                val next = Surface(id, call.argument<List<String>>("browsers")?.toSet())
                surface = next
                keepScreenOn(false)
                entry.open(next, NowPlayingLook.of(call.arguments as Map<*, *>))
            }
            "show" -> surface?.takeIf { it.id == id && entry.isOf(it) }?.let { show(call) }
            "changed" -> if (surface?.let(entry::isOf) == true) entry.libraryChanged()
            "close" -> if (surface?.id == id) end()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    private fun show(call: MethodCall) {
        val wakes = call.argument<List<String>>("wakes")!!
        if (call.hasArgument("cover")) entry.showCover(call.argument("cover"))
        entry.show(
            call.argument<Map<String, Any?>>("shown")?.let(NowPlayingShown::of),
            isAwake = "app" in wakes,
        )
        keepScreenOn("screen" in wakes)
    }

    private fun end() {
        surface?.let(entry::close)
        surface = null
        keepScreenOn(false)
    }

    // --- The activity -------------------------------------------------------

    fun attach(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addOnNewIntentListener(this)
        if (keepsScreenOn) MpxNowPlaying.keepScreenOn(binding.activity, true)
        // Opened from its history it has the intent it was first opened with.
        val isAgain =
            binding.activity.intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!isAgain) onNewIntent(binding.activity.intent)
    }

    fun detach() {
        binding?.removeOnNewIntentListener(this)
        binding = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        if (!intent.getBooleanExtra(MpxNowPlaying.OPENS, false)) return false
        intent.removeExtra(MpxNowPlaying.OPENS)
        if (surface?.let(entry::isOf) == true) entry.opened()
        return true
    }

    // The app may keep it on for its own reasons: only what was turned on here
    // is turned off.
    private fun keepScreenOn(isOn: Boolean) {
        if (isOn == keepsScreenOn) return
        keepsScreenOn = isOn
        MpxNowPlaying.keepScreenOn(binding?.activity, isOn)
    }

    private companion object {
        const val PATIENCE_MS = 2000L
        const val LIBRARY_PATIENCE_MS = 20_000L
    }
}
