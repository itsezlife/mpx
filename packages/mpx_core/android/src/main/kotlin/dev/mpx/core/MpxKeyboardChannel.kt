package dev.mpx.core

import android.content.Context
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import android.view.inputmethod.InputMethodSubtype
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The languages of the keyboard in use as `ChannelKeyboardSource` in Dart asks
 * for them. Everything is on the main thread.
 *
 * Only the keyboard in use is asked about, without a name: an app sees others
 * from Android 11 on only when it declares that it looks for them.
 */
internal class MpxKeyboardChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.keyboard").also { it.setMethodCallHandler(this) }
    private var observer: ContentObserver? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> try {
                watch()
                result.success(report())
            } catch (error: RuntimeException) {
                // A system service that refuses or died; its message may name a keyboard.
                result.error("refused", error.javaClass.simpleName, null)
            }
            "close" -> {
                unwatch()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** The engine goes away. */
    fun detach() {
        channel.setMethodCallHandler(null)
        unwatch()
    }

    private fun report(): Map<String, Any?> {
        val manager = context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
        return mapOf(
            "current" to manager?.currentInputMethodSubtype?.let(::entry),
            // Those the keyboard takes from the system's languages count too.
            "all" to manager?.getEnabledInputMethodSubtypeList(null, true).orEmpty().map(::entry),
        )
    }

    /** `locale` is what keyboards made before there were tags have. */
    @Suppress("DEPRECATION")
    private fun entry(subtype: InputMethodSubtype): Map<String, String> =
        mapOf("mode" to subtype.mode, "tag" to subtype.languageTag, "locale" to subtype.locale)

    /** The settings are watched for a change; what is in them is not read. */
    private fun watch() {
        if (observer != null) return
        val added = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                if (observer === this) channel.invokeMethod("changed", null)
            }
        }
        for (setting in WATCHED) {
            context.contentResolver.registerContentObserver(Settings.Secure.getUriFor(setting), false, added)
        }
        observer = added
    }

    private fun unwatch() {
        observer?.let(context.contentResolver::unregisterContentObserver)
        observer = null
    }

    private companion object {
        val WATCHED = listOf(
            Settings.Secure.DEFAULT_INPUT_METHOD,
            Settings.Secure.SELECTED_INPUT_METHOD_SUBTYPE,
            Settings.Secure.ENABLED_INPUT_METHODS,
        )
    }
}
