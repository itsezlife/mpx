package dev.mpx.cues

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.Build

/** Reads the ringer and Do Not Disturb, and tells of each change on the main thread. */
internal class MpxRingerWatch(private val context: Context, private val changed: (MpxRinger) -> Unit) {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val notices = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private var isWatching = false

    val now: MpxRinger get() = MpxRinger.of(audio.ringerMode, notices.currentInterruptionFilter)

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = changed(now)
    }

    fun start() {
        if (isWatching) return
        isWatching = true
        val events = IntentFilter(AudioManager.RINGER_MODE_CHANGED_ACTION)
        events.addAction(NotificationManager.ACTION_INTERRUPTION_FILTER_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, events, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(receiver, events)
        }
    }

    fun stop() {
        if (!isWatching) return
        isWatching = false
        context.unregisterReceiver(receiver)
    }
}
