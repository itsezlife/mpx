package dev.mpx.mpx_player_example

import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.media.browse.MediaBrowser as CarBrowser
import android.media.session.MediaController as CarController
import android.media.session.MediaSession
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaBrowser
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The app's own library, looked at as a car does: through the system's media
 * browser, and through the media library's own.
 */
@UnstableApi
internal class LibraryProbe(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "dev.mpx.library_probe")
    private val service = ComponentName(activity, "dev.mpx.player.MpxPlaybackService")
    private var car: CarBrowser? = null
    private var browser: MediaBrowser? = null
    private var changes = 0

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        leave()
    }

    private fun leave() {
        car?.disconnect()
        car = null
        browser?.release()
        browser = null
        changes = 0
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        when (call.method) {
            "enter" -> enter(result)
            "leave" -> {
                leave()
                result.success(null)
            }
            // The car's own way.
            "carChildren" -> carChildren(id, result)
            "carPlay" -> {
                CarController(activity, car!!.sessionToken).transportControls.playFromMediaId(id, null)
                result.success(null)
            }
            "isCarSession" -> result.success(car!!.sessionToken == shownToken())
            // The media library's.
            "root" -> browser!!.getLibraryRoot(null).answer(result) { listOf(it.mediaId) }
            "recentRoot" ->
                browser!!.getLibraryRoot(LibraryParams.Builder().setRecent(true).build())
                    .answer(result) { listOf(it.mediaId) }
            "children" ->
                browser!!.getChildren(id!!, call.argument("page")!!, call.argument("size")!!, null)
                    .answer(result) { it.map(::valuesOf) }
            "item" -> browser!!.getItem(id!!).answer(result) { listOf(valuesOf(it)) }
            "subscribe" -> browser!!.subscribe(id!!, null).answer(result) { emptyList() }
            "changes" -> result.success(changes)
            "play" -> {
                browser!!.setMediaItem(MediaItem.Builder().setMediaId(id!!).build())
                browser!!.prepare()
                browser!!.play()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun shownToken(): MediaSession.Token? =
        activity.getSystemService(NotificationManager::class.java).activeNotifications
            .firstNotNullOfOrNull {
                it.notification.extras.getParcelable(Notification.EXTRA_MEDIA_SESSION)
            }

    private fun enter(result: MethodChannel.Result) {
        val listener =
            object : MediaBrowser.Listener {
                override fun onChildrenChanged(
                    browser: MediaBrowser,
                    parentId: String,
                    itemCount: Int,
                    params: LibraryParams?,
                ) {
                    changes += 1
                }
            }
        val made =
            MediaBrowser.Builder(activity, SessionToken(activity, service))
                .setListener(listener)
                .buildAsync()
        made.addListener(
            {
                try {
                    browser = made.get()
                    enterAsCar(result)
                } catch (_: Exception) {
                    result.success(null)
                }
            },
            ContextCompat.getMainExecutor(activity),
        )
    }

    private fun enterAsCar(result: MethodChannel.Result) {
        val callback =
            object : CarBrowser.ConnectionCallback() {
                override fun onConnected() = result.success(car!!.root)

                override fun onConnectionFailed() = result.success(null)
            }
        car = CarBrowser(activity, service, callback, null).also { it.connect() }
    }

    private fun carChildren(id: String?, result: MethodChannel.Result) {
        val folder = id ?: car!!.root
        var isAnswered = false
        fun answer(value: Any?) {
            if (isAnswered) return
            isAnswered = true
            car?.unsubscribe(folder)
            result.success(value)
        }
        car!!.subscribe(
            folder,
            object : CarBrowser.SubscriptionCallback() {
                override fun onChildrenLoaded(
                    parentId: String,
                    children: MutableList<CarBrowser.MediaItem>,
                ) =
                    answer(
                        children.map {
                            mapOf(
                                "id" to it.mediaId,
                                "title" to it.description.title?.toString(),
                                "subtitle" to it.description.subtitle?.toString(),
                                "isFolder" to it.isBrowsable,
                                "isPlayable" to it.isPlayable,
                                "hasPicture" to (it.description.iconBitmap != null),
                            )
                        },
                    )

                override fun onError(parentId: String) = answer(null)
            },
        )
    }

    private fun valuesOf(item: MediaItem) =
        mapOf(
            "id" to item.mediaId,
            "title" to item.mediaMetadata.title?.toString(),
            "isFolder" to item.mediaMetadata.isBrowsable,
            "isPlayable" to item.mediaMetadata.isPlayable,
        )

    // Null for a refusal.
    private fun <T : Any> ListenableFuture<LibraryResult<T>>.answer(
        result: MethodChannel.Result,
        read: (T) -> List<Any?>,
    ) = addListener(
        {
            try {
                val answer = get()
                result.success(
                    if (answer.resultCode != LibraryResult.RESULT_SUCCESS) null
                    else answer.value?.let(read) ?: emptyList<Any?>(),
                )
            } catch (error: Exception) {
                result.error("library", "$error", null)
            }
        },
        ContextCompat.getMainExecutor(activity),
    )
}
