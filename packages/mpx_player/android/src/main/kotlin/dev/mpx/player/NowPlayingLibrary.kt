package dev.mpx.player

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionError
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.AsyncFunction
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.google.common.util.concurrent.MoreExecutors
import com.google.common.util.concurrent.SettableFuture
import java.util.concurrent.Executors

/**
 * What a car's screen finds in the app: the entries of the `PlaybackLibrary` its
 * surface was given, asked of Dart one page at a time. Nothing is kept here.
 *
 * A car may come before the app has started its Dart side: it waits a while.
 */
@UnstableApi
internal class NowPlayingLibrary(private val context: Context) {
    private val access = LibraryAccess(context.packageName)
    private val main = Handler(Looper.getMainLooper())
    private val reading = Executors.newSingleThreadExecutor()
    private val waiting = mutableListOf<SettableFuture<NowPlayingOwner>>()

    /** The folders someone looked into, to be told of a change. */
    private val seen = mutableSetOf<String>()
    private var owner: NowPlayingOwner? = null

    private val top =
        MediaItem.Builder()
            .setMediaId(TOP)
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(context.applicationInfo.loadLabel(context.packageManager))
                    .setIsBrowsable(true)
                    .setIsPlayable(false)
                    .setMediaType(MediaMetadata.MEDIA_TYPE_FOLDER_MIXED)
                    .build(),
            )
            .build()

    /** [owner] has the entry now, or nobody. */
    fun open(owner: NowPlayingOwner?, session: MediaLibrarySession) {
        this.owner = owner
        if (owner == null) return
        waiting.toList().forEach { it.set(owner) }
        changed(session)
    }

    /** The entries are others. */
    fun changed(session: MediaLibrarySession) {
        for (folder in seen) session.notifyChildrenChanged(folder, Int.MAX_VALUE, null)
    }

    // Answered at once: the system's browser waits for it on the main thread.
    fun root(
        browser: MediaSession.ControllerInfo,
        params: LibraryParams?,
    ): ListenableFuture<LibraryResult<MediaItem>> {
        val owner = owner
        val error =
            when {
                // What played last is asked for to be played without the app.
                params?.isRecent == true -> SessionError.ERROR_NOT_SUPPORTED
                owner == null -> null
                else -> refusalOf(browser, owner)
            }
        return Futures.immediateFuture(
            if (error == null) LibraryResult.ofItem(top, null) else LibraryResult.ofError(error),
        )
    }

    fun item(
        browser: MediaSession.ControllerInfo,
        id: String,
    ): ListenableFuture<LibraryResult<MediaItem>> {
        if (id == TOP) return root(browser, null)
        return ask(browser, "entry", mapOf("id" to id)) { answer ->
            if (answer == null) LibraryResult.ofError(SessionError.ERROR_BAD_VALUE)
            else LibraryResult.ofItem(itemOf(answer as Map<*, *>), null)
        }
    }

    fun children(
        browser: MediaSession.ControllerInfo,
        folder: String,
        page: Int,
        size: Int,
    ): ListenableFuture<LibraryResult<ImmutableList<MediaItem>>> {
        val asked =
            mapOf(
                "folder" to folder.takeIf { it != TOP },
                "page" to page,
                // Who does not know pages asks for all there is.
                "size" to minOf(size, MOST),
            )
        return ask(browser, "entries", asked) { answer ->
            val items = (answer as List<*>? ?: emptyList<Any?>()).map { itemOf(it as Map<*, *>) }
            LibraryResult.ofItemList(items, null)
        }.also { asking ->
            asking.addListener(
                { if (asking.get().resultCode == LibraryResult.RESULT_SUCCESS) seen += folder },
                main::post,
            )
        }
    }

    /** Plays the item named [id]; fails when there is none for [browser]. */
    fun play(browser: MediaSession.ControllerInfo, id: String): ListenableFuture<Unit> =
        whenOpen { owner ->
            check(refusalOf(browser, owner) == null) { "no library for ${browser.packageName}" }
            Futures.transform(
                owner.ask("play", mapOf("id" to id)),
                { check(it == true) { "no such item" } },
                MoreExecutors.directExecutor(),
            )
        }

    private fun <T : Any> ask(
        browser: MediaSession.ControllerInfo,
        method: String,
        arguments: Map<String, Any?>,
        read: (Any?) -> LibraryResult<T>,
    ): ListenableFuture<LibraryResult<T>> {
        val answer =
            whenOpen { owner ->
                val error = refusalOf(browser, owner)
                if (error != null) Futures.immediateFuture(LibraryResult.ofError<T>(error))
                // Pictures are read there.
                else Futures.transform(owner.ask(method, arguments), { read(it) }, reading)
            }
        return Futures.catching(
            answer,
            Exception::class.java,
            { LibraryResult.ofError<T>(SessionError.ERROR_IO) },
            MoreExecutors.directExecutor(),
        )
    }

    private fun <T> whenOpen(then: (NowPlayingOwner) -> ListenableFuture<T>): ListenableFuture<T> {
        val opened = SettableFuture.create<NowPlayingOwner>()
        val owner = owner
        if (owner != null) {
            opened.set(owner)
        } else {
            waiting += opened
            main.postDelayed(
                { opened.setException(IllegalStateException("the app has not opened its library")) },
                PATIENCE_MS,
            )
            opened.addListener({ waiting -= opened }, main::post)
        }
        return Futures.transformAsync(
            opened,
            AsyncFunction { then(it!!) },
            MoreExecutors.directExecutor(),
        )
    }

    private fun refusalOf(browser: MediaSession.ControllerInfo, owner: NowPlayingOwner): Int? {
        val browsers = owner.browsers ?: return SessionError.ERROR_NOT_SUPPORTED
        val isLetIn = access.lets(browser.packageName, browser.isTrusted, browsers)
        return if (isLetIn) null else SessionError.ERROR_PERMISSION_DENIED
    }

    private fun itemOf(entry: Map<*, *>): MediaItem {
        val isFolder = entry["isFolder"] as Boolean
        val metadata =
            MediaMetadata.Builder()
                .setTitle(entry["title"] as String)
                .setSubtitle(entry["subtitle"] as String?)
                .setIsBrowsable(isFolder)
                .setIsPlayable(!isFolder)
                .setDurationMs((entry["duration"] as Number?)?.let { it.toLong() / 1000 })
        if (isFolder) metadata.setMediaType(MediaMetadata.MEDIA_TYPE_FOLDER_MIXED)
        val cover = entry["cover"] as Map<*, *>?
        val uri = cover?.get("uri") as String?
        if (uri != null) {
            metadata.setArtworkUri(Uri.parse(uri))
        } else if (cover != null) {
            // A page goes over in one message: its pictures are small.
            NowPlayingCovers.read(context, cover, SIDE)?.let {
                metadata.setArtworkData(it.encoded, MediaMetadata.PICTURE_TYPE_FRONT_COVER)
            }
        }
        return MediaItem.Builder()
            .setMediaId(entry["id"] as String)
            .setMediaMetadata(metadata.build())
            .build()
    }

    private companion object {
        const val TOP = "dev.mpx.now_playing.library"
        const val MOST = 100
        const val SIDE = 128
        const val PATIENCE_MS = 10_000L
    }
}
