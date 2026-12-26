package dev.mpx.cues

import android.app.NotificationManager
import android.media.AudioManager

/** The ringer as `AndroidDeviceRinger` in Dart is told of it. */
internal data class MpxRinger(val mode: String, val isQuiet: Boolean) {
    companion object {
        /** From the system's numbers for the ringer and the interruption filter. */
        fun of(ringer: Int, filter: Int) = MpxRinger(
            mode = when (ringer) {
                AudioManager.RINGER_MODE_SILENT -> "silent"
                AudioManager.RINGER_MODE_VIBRATE -> "vibrate"
                else -> "normal"
            },
            isQuiet = filter != NotificationManager.INTERRUPTION_FILTER_ALL &&
                filter != NotificationManager.INTERRUPTION_FILTER_UNKNOWN,
        )
    }
}
