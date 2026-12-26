package dev.mpx.player

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaController
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors

/** Who tells the entry what to show and hears its commands. */
internal interface NowPlayingOwner {
    /** Asks Dart for [command]; done once what came of it is told. */
    fun send(command: String, value: Any?): ListenableFuture<*>

    /** The apps that may look into its library; null when it has none. */
    val browsers: Set<String>?

    /** Asks Dart for something of its library. */
    fun ask(method: String, arguments: Map<String, Any?>): ListenableFuture<Any?>
}

/**
 * The app's entry in the system's media controls: its one media session, its
 * notification, and [MpxPlaybackService] while the app has to stay awake.
 *
 * One for the process, and the session with it: it is made once and never
 * again, whatever starts and stops. On some devices a new session with every
 * item pauses the other players and mutes the sound.
 *
 * On the main thread.
 */
@UnstableApi
@SuppressLint("StaticFieldLeak") // The application's context alone.
internal class MpxNowPlaying private constructor(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val player = NowPlayingPlayer(::ask)
    private val notifications = NowPlayingNotifications(context, ::press)
    private val library = NowPlayingLibrary(context)
    private val covers = NowPlayingCovers(context) { refresh() }
    private val life =
        ServiceLife(
            start = ::startService,
            leave = ::leaveService,
            later = { ms, task -> main.postDelayed(task, ms) },
            cancel = main::removeCallbacks,
        )

    private var owner: NowPlayingOwner? = null
    private var look: NowPlayingLook? = null
    private var shown: NowPlayingShown? = null
    private var isAwake = false
    private var service: MpxPlaybackService? = null
    private var posted: List<Any?>? = null

    // Held for as long as the session: it disconnects once it is let go.
    private var buttonsShown: ListenableFuture<MediaController>? = null

    init {
        // A service refused out of its user's sight may start now.
        (context as Application).registerActivityLifecycleCallbacks(
            object : Application.ActivityLifecycleCallbacks {
                override fun onActivityResumed(activity: Activity) = life.tell(isAwake, shown != null)

                override fun onActivityCreated(activity: Activity, state: Bundle?) = Unit

                override fun onActivityStarted(activity: Activity) = Unit

                override fun onActivityPaused(activity: Activity) = Unit

                override fun onActivityStopped(activity: Activity) = Unit

                override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = Unit

                override fun onActivityDestroyed(activity: Activity) = Unit
            },
        )
    }

    /** The one session: of the notification, and of a car. */
    val session: MediaLibrarySession by lazy {
        MediaLibrarySession.Builder(context, player, Controllers())
            .setId("dev.mpx.now_playing")
            .build()
            .also(::showButtons)
    }

    // The session gives the system's own screens its buttons beyond the usual
    // ones once a controller for its notification has connected.
    private fun showButtons(session: MediaSession) {
        buttonsShown =
            MediaController.Builder(context, session.token)
                .setConnectionHints(
                    Bundle().apply {
                        putBoolean(MediaController.KEY_MEDIA_NOTIFICATION_CONTROLLER_FLAG, true)
                    },
                )
                .buildAsync()
    }

    // --- What Dart tells ----------------------------------------------------

    /** [owner] has the entry from now on; what another showed goes. */
    fun open(owner: NowPlayingOwner, look: NowPlayingLook) {
        this.owner = owner
        this.look = look
        life.staysForMs = look.staysForMs
        covers.ask(null)
        player.canStart = owner.browsers != null
        tell(null, isAwake = false)
        library.open(owner, session)
    }

    /** The entries of the library are others. */
    fun libraryChanged() = library.changed(session)

    /** Whether [owner] has the entry. */
    fun isOf(owner: NowPlayingOwner) = this.owner === owner

    /** The cover of what is shown next is [source]. */
    fun showCover(source: Map<*, *>?) = covers.ask(source)

    /** Shows [shown], or nothing; [isAwake] keeps the app running. */
    fun show(shown: NowPlayingShown?, isAwake: Boolean) = tell(shown, isAwake)

    /** [owner] is done. */
    fun close(owner: NowPlayingOwner) {
        if (this.owner !== owner) return
        this.owner = null
        covers.ask(null)
        player.canStart = false
        tell(null, isAwake = false)
        library.open(null, session)
    }

    private fun tell(shown: NowPlayingShown?, isAwake: Boolean) {
        this.shown = shown
        this.isAwake = isAwake
        refresh()
        life.tell(isAwake, isShown = shown != null)
    }

    private fun refresh() {
        val shown = shown
        player.show(shown, covers.cover?.encoded)
        if (shown != null) {
            session.setSessionActivity(openIntent())
            session.setMediaButtonPreferences(
                buttons().filter { !it.isStandard }.map { button ->
                    CommandButton.Builder(button.icon)
                        .setDisplayName(button.title)
                        .setSessionCommand(commandOf(button.key))
                        .setSlots(CommandButton.SLOT_OVERFLOW)
                        .build()
                },
            )
        }
        post()
    }

    private fun buttons(): List<NowPlayingButton> {
        return NowPlayingButton.of(shown ?: return emptyList(), look ?: return emptyList())
    }

    // --- The notification ---------------------------------------------------

    private fun post() {
        val shown = shown
        if (shown == null && service == null) {
            posted = null
            return notifications.cancel()
        }
        // The system drops the updates of an app that posts too many: a seek is
        // none, the session has it.
        val now = listOf(shown?.copy(positionMs = 0, speed = 1f), covers.cover, service != null)
        if (now == posted) return
        posted = now
        notifications.post(notification())
    }

    private fun notification() =
        when (val shown = shown) {
            null -> notifications.ofNothing(look)
            else -> notifications.of(shown, look!!, session, covers.cover, openIntent())
        }

    // Brings the app back as its launcher does, and says what for: see
    // NowPlayingChannel.
    private fun openIntent(): PendingIntent? {
        if (shown?.controls?.contains("open") != true) return null
        val intent =
            context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        return PendingIntent.getActivity(
            context,
            NowPlayingNotifications.ID,
            intent.putExtra(OPENS, true),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    // --- The service --------------------------------------------------------

    private val isDeclared by lazy {
        try {
            context.packageManager.getServiceInfo(ComponentName(context, MpxPlaybackService::class.java), 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            Log.w(TAG, "the app does not declare MpxPlaybackService: nothing keeps it awake")
            false
        }
    }

    private fun startService(): Boolean {
        if (!isDeclared) return false
        return try {
            ContextCompat.startForegroundService(context, Intent(context, MpxPlaybackService::class.java))
            true
        } catch (error: IllegalStateException) {
            // Out of its user's sight the app may not, unless the system lets it.
            Log.w(TAG, "the system refused the service", error)
            false
        }
    }

    /** The service was started and has to come to the foreground now. */
    fun started(service: MpxPlaybackService) {
        this.service = service
        try {
            ServiceCompat.startForeground(
                service,
                NowPlayingNotifications.ID,
                notification(),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } catch (error: RuntimeException) {
            // The type or its permission is not in the app's manifest, or the
            // system does not let the app.
            Log.e(TAG, "the service may not be in the foreground", error)
        }
        life.started()
        post()
    }

    /** The service is gone. */
    fun gone(service: MpxPlaybackService) {
        if (this.service !== service) return
        this.service = null
        life.gone()
    }

    private fun leaveService() {
        val service = service ?: return
        this.service = null
        ServiceCompat.stopForeground(
            service,
            if (shown == null) ServiceCompat.STOP_FOREGROUND_REMOVE else Service.STOP_FOREGROUND_DETACH,
        )
        service.stopSelf()
        post()
    }

    // --- Commands -----------------------------------------------------------

    private fun ask(command: String, value: Any?): ListenableFuture<*> =
        owner?.send(command, value) ?: Futures.immediateVoidFuture()

    private fun press(key: String) {
        val button = buttons().firstOrNull { it.key == key }
        when {
            button != null -> ask(button.command, button.value)
            // The entry was put away; there need not be a button for it.
            key == "stop" -> ask("stop", null)
        }
    }

    /** The user came by the entry. */
    fun opened() {
        ask("open", null)
    }

    private fun commandOf(key: String) = SessionCommand("dev.mpx.now_playing.$key", Bundle.EMPTY)

    private inner class Controllers : MediaLibrarySession.Callback {
        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
        ): MediaSession.ConnectionResult {
            val commands =
                MediaSession.ConnectionResult.DEFAULT_SESSION_AND_LIBRARY_COMMANDS.buildUpon()
                    .remove(SessionCommand.COMMAND_CODE_LIBRARY_SEARCH)
                    .remove(SessionCommand.COMMAND_CODE_LIBRARY_GET_SEARCH_RESULT)
            for (key in CUSTOM) commands.add(commandOf(key))
            return MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                .setAvailableSessionCommands(commands.build())
                .build()
        }

        override fun onCustomCommand(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
            customCommand: SessionCommand,
            args: Bundle,
        ): ListenableFuture<SessionResult> {
            press(customCommand.customAction.substringAfterLast('.'))
            return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
        }

        override fun onGetLibraryRoot(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            params: LibraryParams?,
        ) = library.root(browser, params)

        override fun onGetItem(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            mediaId: String,
        ) = library.item(browser, mediaId)

        override fun onGetChildren(
            session: MediaLibrarySession,
            browser: MediaSession.ControllerInfo,
            parentId: String,
            page: Int,
            pageSize: Int,
            params: LibraryParams?,
        ) = library.children(browser, parentId, page, pageSize)

        // An entry of the library was chosen. Dart plays it, with its folder.
        override fun onSetMediaItems(
            mediaSession: MediaSession,
            controller: MediaSession.ControllerInfo,
            mediaItems: MutableList<MediaItem>,
            startIndex: Int,
            startPositionMs: Long,
        ): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
            val chosen =
                mediaItems.getOrNull(if (startIndex == C.INDEX_UNSET) 0 else startIndex)
                    ?: return Futures.immediateFailedFuture(UnsupportedOperationException())
            return Futures.transform(
                library.play(controller, chosen.mediaId),
                { MediaSession.MediaItemsWithStartPosition(mediaItems, startIndex, startPositionMs) },
                MoreExecutors.directExecutor(),
            )
        }
    }

    companion object {
        /** Set in the intent of the app's activity when the entry was tapped. */
        const val OPENS = "dev.mpx.now_playing.OPEN"
        private const val TAG = "mpx_now_playing"
        private val CUSTOM = listOf("shuffle", "repeat", "back", "forward", "stop")

        private var only: MpxNowPlaying? = null

        /** The process' entry. */
        fun of(context: Context): MpxNowPlaying =
            only ?: MpxNowPlaying(context.applicationContext).also { only = it }

        /** Keeps the screen of [activity] on, or no longer. */
        fun keepScreenOn(activity: Activity?, isOn: Boolean) {
            val window = activity?.window ?: return
            if (isOn) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }
}
