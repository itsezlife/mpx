package dev.mpx.player

import android.content.Intent
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession

/**
 * Keeps the app running while it plays out of its user's sight, and shows the
 * system's controllers its media session: what `AndroidNowPlayingSurface` tells.
 *
 * It is in the foreground while the surface's state asks for the app to stay
 * awake, and a while after a pause; then it stops. The session outlives it.
 *
 * The host declares it in its own manifest. The plugin's does not, so an app
 * without background audio asks for no foreground service:
 *
 * ```xml
 * <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
 * <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
 * <service
 *     android:name="dev.mpx.player.MpxPlaybackService"
 *     android:foregroundServiceType="mediaPlayback"
 *     android:exported="true">
 *   <intent-filter>
 *     <action android:name="androidx.media3.session.MediaSessionService" />
 *   </intent-filter>
 * </service>
 * ```
 *
 * An app that gives its surface a `PlaybackLibrary` names two more actions there,
 * `androidx.media3.session.MediaLibraryService` and
 * `android.media.browse.MediaBrowserService`.
 */
@UnstableApi
class MpxPlaybackService : MediaLibraryService() {
    private val entry by lazy { MpxNowPlaying.of(this) }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession =
        entry.session

    // Started by the app or, with a media button, by the system. Without the app
    // there is nothing to bring back.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        entry.started(this)
        super.onStartCommand(intent, flags, startId)
        return START_NOT_STICKY
    }

    // The notification and the foreground are the entry's.
    override fun onUpdateNotification(session: MediaSession, startInForegroundRequired: Boolean) =
        Unit

    // The app was swiped away. What plays goes with its engine, which tells; an
    // engine that outlives its activity plays on.
    override fun onTaskRemoved(rootIntent: Intent?) = Unit

    override fun onDestroy() {
        entry.gone(this)
        // The session stays, for the service after this one.
        if (isSessionAdded(entry.session)) removeSession(entry.session)
        super.onDestroy()
    }
}
