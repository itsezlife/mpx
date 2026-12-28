package dev.mpx.core

import android.annotation.TargetApi
import android.content.Context
import android.media.AudioManager
import android.os.Build
import android.os.Handler
import android.telephony.PhoneStateListener
import android.telephony.TelephonyManager

/**
 * Tells whether the phone rings or is in a call, on [events]' thread. It needs
 * no permission: from Android 12 on the audio mode says it, before that the
 * telephony, whose state is not guarded there.
 *
 * A call that rings without a sound changes no mode, so from Android 12 on it
 * is told of once it is answered. Calls of other apps over the internet are not
 * the phone's and are not told of: they take the focus like any app.
 */
internal class MpxPhoneCalls(
    private val context: Context,
    private val events: Handler,
    private val onFailed: (RuntimeException) -> Unit,
    private val onChanged: (Boolean) -> Unit,
) {
    // Of a type that older systems do not have, or do not have any more.
    private var modes: Any? = null
    private var states: Any? = null

    fun open() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) hearModes() else hearStates()
    }

    fun close() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) leaveModes() else leaveStates()
    }

    private val audio get() = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    @TargetApi(Build.VERSION_CODES.S)
    private fun hearModes() {
        val listener = AudioManager.OnModeChangedListener { mode -> onChanged(isCall(mode)) }
        audio.addOnModeChangedListener({ events.post(it) }, listener)
        modes = listener
    }

    @TargetApi(Build.VERSION_CODES.S)
    private fun leaveModes() {
        (modes as? AudioManager.OnModeChangedListener)?.let(audio::removeOnModeChangedListener)
        modes = null
    }

    private val telephony get() = context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager

    /** The listener speaks on the thread it was made on. */
    private fun onEvents(work: () -> Unit) {
        events.post {
            try {
                work()
            } catch (error: RuntimeException) {
                onFailed(error)
            }
        }
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    private fun hearStates() {
        onEvents {
            val listener = object : PhoneStateListener() {
                override fun onCallStateChanged(state: Int, phoneNumber: String?) =
                    onChanged(state != TelephonyManager.CALL_STATE_IDLE)
            }
            states = listener
            telephony?.listen(listener, PhoneStateListener.LISTEN_CALL_STATE)
        }
    }

    @Suppress("DEPRECATION")
    private fun leaveStates() {
        onEvents {
            (states as? PhoneStateListener)?.let { telephony?.listen(it, PhoneStateListener.LISTEN_NONE) }
            states = null
        }
    }

    companion object {
        // By value: the last two are newer than the oldest Android there is.
        private const val RINGTONE = 1
        private const val IN_CALL = 2
        private const val CALL_SCREENING = 4
        private const val CALL_REDIRECT = 5

        /** Whether [mode] is the phone's: any app sets the one of its own calls. */
        fun isCall(mode: Int): Boolean =
            mode == RINGTONE || mode == IN_CALL || mode == CALL_SCREENING || mode == CALL_REDIRECT
    }
}
