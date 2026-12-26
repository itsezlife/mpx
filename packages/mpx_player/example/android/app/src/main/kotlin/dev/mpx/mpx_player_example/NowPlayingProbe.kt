package dev.mpx.mpx_player_example

import android.app.Activity
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.media.MediaMetadata
import android.media.session.PlaybackState
import android.media.session.MediaController as PlatformController
import android.media.session.MediaSession as PlatformSession
import android.view.WindowManager
import androidx.core.content.ContextCompat
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The app's own entry in the notifications, seen and pressed from the system's
 * side: what it posted, what a controller of its session reads, which service
 * runs. It reads no other app's.
 */
@UnstableApi
@Suppress("DEPRECATION")
internal class NowPlayingProbe(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.now_playing_probe")
    private val notifications = activity.getSystemService(NotificationManager::class.java)
    private var controller: MediaController? = null
    private var token: PlatformSession.Token? = null
    private var kept: PlatformSession.Token? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        controller?.release()
        controller = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "read" -> withController(result) { result.success(read(it)) }
            "press" ->
                withController(result) {
                    if (it != null) press(it, call.argument("name")!!, call.argument("value"))
                    result.success(null)
                }
            "wakes" -> result.success(wakes())
            "service" -> result.success(service())
            "isSameSession" -> {
                val before = kept
                kept = tokenOf(entry())
                result.success(before != null && before == kept)
            }
            // The system's own controls: through its media session service, by no
            // controller of the library's.
            "systemPause" ->
                result.success(
                    tokenOf(entry())?.let {
                        PlatformController(activity, it).transportControls.pause()
                        true
                    } ?: false,
                )
            // What a finger on the notification does.
            "tap" -> result.success(send(entry()?.contentIntent))
            "swipe" -> result.success(send(entry()?.deleteIntent))
            "button" -> result.success(send(buttonNamed(call.argument("title")!!)))
            "leave" -> result.success(activity.moveTaskToBack(true))
            else -> result.notImplemented()
        }
    }

    private fun entry(): Notification? =
        notifications.activeNotifications
            .map { it.notification }
            .firstOrNull { tokenOf(it) != null }

    private fun tokenOf(entry: Notification?): PlatformSession.Token? =
        entry?.extras?.getParcelable(Notification.EXTRA_MEDIA_SESSION)

    private fun buttonNamed(title: String): PendingIntent? =
        entry()?.actions?.firstOrNull { it.title == title }?.actionIntent

    private fun send(intent: PendingIntent?): Boolean {
        intent?.send() ?: return false
        return true
    }

    /** Gives [then] a controller of the session the entry names, or null. */
    private fun withController(result: MethodChannel.Result, then: (MediaController?) -> Unit) {
        val shown = tokenOf(entry())
        if (shown != null && shown == token && controller?.isConnected == true) return then(controller)
        controller?.release()
        controller = null
        token = shown
        if (shown == null) return then(null)
        val main = ContextCompat.getMainExecutor(activity)
        val named = SessionToken.createSessionToken(activity, shown)
        named.addListener(
            {
                val made = MediaController.Builder(activity, named.get()).buildAsync()
                made.addListener(
                    {
                        try {
                            controller = made.get()
                            then(controller)
                        } catch (error: Exception) {
                            result.error("controller", "$error", null)
                        }
                    },
                    main,
                )
            },
            main,
        )
    }

    private fun read(controller: MediaController?): Map<String, Any?>? {
        val entry = entry() ?: return null
        if (controller == null) return null
        // As the system's own screens read it.
        val system = PlatformController(activity as Context, tokenOf(entry)!!)
        val metadata = system.metadata
        val state = system.playbackState
        val picture = metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
        return mapOf(
            "title" to metadata?.getString(MediaMetadata.METADATA_KEY_TITLE),
            "performer" to metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST),
            "album" to metadata?.getString(MediaMetadata.METADATA_KEY_ALBUM),
            "duration" to metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION),
            "picture" to picture?.let { listOf(it.width, it.height) },
            "isPlaying" to (state?.state == PlaybackState.STATE_PLAYING),
            "isLoading" to (state?.state == PlaybackState.STATE_BUFFERING),
            "speed" to state?.playbackSpeed?.toDouble(),
            "position" to controller.currentPosition,
            "repeat" to controller.repeatMode,
            "isShuffled" to controller.shuffleModeEnabled,
            "back" to controller.seekBackIncrement,
            "customs" to state?.customActions?.map { it.name.toString() },
            "controls" to controls(controller),
            "entry" to mapOf(
                "title" to entry.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
                "text" to entry.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString(),
                "channel" to entry.channelId,
                "buttons" to entry.actions?.map { it.title.toString() },
                "compact" to entry.extras.getIntArray(Notification.EXTRA_COMPACT_ACTIONS)?.toList(),
                "isOngoing" to (entry.flags and Notification.FLAG_ONGOING_EVENT != 0),
                "hasPicture" to (entry.getLargeIcon() != null),
            ),
        )
    }

    private fun controls(controller: MediaController): List<String> {
        val commands = controller.availableCommands
        return buildList {
            if (commands.contains(Player.COMMAND_PLAY_PAUSE)) add("playPause")
            if (commands.contains(Player.COMMAND_STOP)) add("stop")
            if (commands.contains(Player.COMMAND_SEEK_TO_PREVIOUS)) add("previous")
            if (commands.contains(Player.COMMAND_SEEK_TO_NEXT)) add("next")
            if (commands.contains(Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM)) add("seek")
            if (commands.contains(Player.COMMAND_SEEK_BACK)) add("skip")
            if (commands.contains(Player.COMMAND_SET_REPEAT_MODE)) add("repeat")
            if (commands.contains(Player.COMMAND_SET_SHUFFLE_MODE)) add("shuffle")
            if (commands.contains(Player.COMMAND_SET_SPEED_AND_PITCH)) add("speed")
            if (commands.contains(Player.COMMAND_SET_VOLUME)) add("volume")
            if (controller.sessionActivity != null) add("open")
        }
    }

    private fun press(controller: MediaController, name: String, value: Any?) {
        when (name) {
            "play" -> controller.play()
            "pause" -> controller.pause()
            "stop" -> controller.stop()
            "previous" -> controller.seekToPrevious()
            "next" -> controller.seekToNext()
            "seekTo" -> controller.seekTo((value as Number).toLong())
            "back" -> controller.seekBack()
            "forward" -> controller.seekForward()
            "setRepeat" -> controller.repeatMode = value as Int
            "setShuffled" -> controller.shuffleModeEnabled = value as Boolean
            "setSpeed" -> controller.setPlaybackSpeed((value as Double).toFloat())
            "setVolume" -> controller.volume = (value as Double).toFloat()
            "open" -> controller.sessionActivity?.send()
            else -> error("no button $name")
        }
    }

    private fun service() =
        activity.getSystemService(ActivityManager::class.java)
            .getRunningServices(Int.MAX_VALUE)
            .firstOrNull { it.service.className == "dev.mpx.player.MpxPlaybackService" }
            ?.let { mapOf("isInForeground" to it.foreground, "since" to it.activeSince) }

    private fun wakes() = buildList {
        if (service()?.get("isInForeground") == true) add("app")
        val flags = activity.window.attributes.flags
        if (flags and WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON != 0) add("screen")
    }
}
