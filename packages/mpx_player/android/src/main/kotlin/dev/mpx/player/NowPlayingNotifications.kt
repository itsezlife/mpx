package dev.mpx.player

import android.annotation.SuppressLint
import android.app.Notification
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.util.Log
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaStyleNotificationHelper

/**
 * The entry as a notification. From Android 13 on the system draws its media
 * entries from the session and takes from this one only that it is there.
 *
 * [onButton] is told of a press by the button's key, "stop" also when the entry
 * is put away.
 */
@UnstableApi
internal class NowPlayingNotifications(
    private val context: Context,
    private val onButton: (String) -> Unit,
) {
    private val manager = NotificationManagerCompat.from(context)
    private val action = "${context.packageName}.mpx.now_playing"

    init {
        // Lives with the app: with the app gone there is nothing to press for.
        ContextCompat.registerReceiver(
            context,
            object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    intent.getStringExtra(KEY)?.let(onButton)
                }
            },
            IntentFilter(action),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    // The entry of a media session needs no permission of the app's user.
    @SuppressLint("MissingPermission")
    fun post(notification: Notification) = manager.notify(ID, notification)

    fun cancel() = manager.cancel(ID)

    /** The entry that shows [shown]. */
    fun of(
        shown: NowPlayingShown,
        look: NowPlayingLook,
        session: MediaSession,
        cover: NowPlayingCover?,
        open: PendingIntent?,
    ): Notification {
        val buttons = NowPlayingButton.of(shown, look).take(MOST_BUTTONS)
        val compact = buttons.indices.filter { buttons[it].control in look.compactButtons }
        val builder =
            builder(look)
                .setContentTitle(shown.title)
                .setContentText(shown.performer)
                .setSubText(shown.album)
                .setLargeIcon(cover?.picture)
                .setContentIntent(open)
                .setDeleteIntent(if ("stop" in shown.controls) press("stop", -1) else null)
                .setOngoing(shown.isOn)
                .setStyle(
                    MediaStyleNotificationHelper.MediaStyle(session)
                        .setShowActionsInCompactView(*compact.take(MOST_COMPACT).toIntArray()),
                )
        buttons.forEachIndexed { at, button ->
            val icon = CommandButton.getIconResIdForIconConstant(button.icon)
            builder.addAction(icon, button.title, press(button.key, at))
        }
        return builder.build()
    }

    /**
     * What stands for the service while nothing is shown: the system has every
     * service in the foreground show something. It says the app's name alone.
     */
    fun ofNothing(look: NowPlayingLook?): Notification =
        builder(look)
            .setContentTitle(context.applicationInfo.loadLabel(context.packageManager))
            .setOngoing(true)
            .build()

    private fun builder(look: NowPlayingLook?): NotificationCompat.Builder {
        val channel = look?.channelId ?: OWN_CHANNEL
        prepare(channel, look?.words?.get("channel"))
        return NotificationCompat.Builder(context, channel)
            .setSmallIcon(iconOf(look?.icon))
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setShowWhen(false)
            .setOnlyAlertOnce(true)
            .setSilent(true)
    }

    // One the app made is left as it is; the name of its own follows the
    // language.
    private fun prepare(channel: String, name: String?) {
        val existing = manager.getNotificationChannelCompat(channel)
        if (existing != null && (channel != OWN_CHANNEL || name == null)) return
        if (existing != null && existing.name == name) return
        manager.createNotificationChannel(
            NotificationChannelCompat.Builder(channel, NotificationManagerCompat.IMPORTANCE_LOW)
                .setName(name ?: context.applicationInfo.loadLabel(context.packageManager))
                .setShowBadge(false)
                .build(),
        )
    }

    @SuppressLint("DiscouragedApi")
    private fun iconOf(name: String?): Int {
        if (name == null) return androidx.media3.session.R.drawable.media3_notification_small_icon
        val icon = context.resources.getIdentifier(name, "drawable", context.packageName)
        if (icon != 0) return icon
        Log.w(TAG, "the app has no drawable $name")
        return androidx.media3.session.R.drawable.media3_notification_small_icon
    }

    private fun press(key: String, at: Int): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            at + 1,
            Intent(action).setPackage(context.packageName).putExtra(KEY, key),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    companion object {
        /**
         * The entry's id among the app's notifications: "mpp". Every package
         * of mpx posts under an id of its own, as the app has one set of them.
         */
        const val ID = 0x6d7070
        private const val TAG = "mpx_now_playing"
        private const val KEY = "button"
        private const val OWN_CHANNEL = "dev.mpx.now_playing"
        private const val MOST_BUTTONS = 5
        private const val MOST_COMPACT = 3
    }
}
