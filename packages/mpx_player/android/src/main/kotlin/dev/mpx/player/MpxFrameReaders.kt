package dev.mpx.player

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaDataSource
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.media3.common.util.UnstableApi
import androidx.media3.inspector.MediaExtractorCompat
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max

/**
 * The platform's frame readers ([PlayerFrameHostApi]), one per open video.
 * Every call is on the main thread.
 */
@UnstableApi
internal class MpxFrameReaders(private val context: Context) : PlayerFrameHostApi {
    private val readers = HashMap<Long, MpxFrameReader>()
    private var nextId = 1L

    override fun openFrames(source: NativePlayerSource): Long {
        // Later versions only append to the table: an older one is refused
        // rather than misread.
        if (source.fileUrl == null &&
            HbcNative.version(source.readerApi) < HbcNative.expectedVersion()
        ) {
            throw MpxFrameReader.unreadable("the bytes cache's native reader is of an older version")
        }
        val id = nextId++
        readers[id] = MpxFrameReader(context, source)
        return id
    }

    override fun readFrame(request: NativeFrameRequest, callback: (Result<NativeFrame?>) -> Unit) {
        val reader = readers[request.readerId] ?: return callback(Result.success(null))
        reader.read(request, callback)
    }

    override fun cancelFrame(readerId: Long) {
        readers[readerId]?.cancel()
    }

    override fun closeFrames(readerId: Long) {
        readers.remove(readerId)?.close()
    }

    /** Closes every reader; their running requests answer null. */
    fun closeAll() {
        readers.values.forEach { it.close() }
        readers.clear()
    }
}

/**
 * Reads single frames of one video, one at a time: the time of the frame from
 * its samples ([SampleTimes]), its picture from the metadata retriever, which
 * applies the track's rotation and gives standard range.
 *
 * The samples are read as the player reads them, not by the platform's
 * extractor: the two round times and read edit lists differently, and asked
 * for the time of the frame a player stands on, that one may give the frame
 * before.
 *
 * Both are opened at the first frame and kept, on the reader's own thread;
 * reads block there while bytes are missing. A cancel wakes them, and what was
 * open is opened again for the next frame: a retriever whose source failed is
 * not to be trusted.
 */
@UnstableApi
internal class MpxFrameReader(
    private val context: Context,
    private val source: NativePlayerSource,
) {
    private class Job(callback: (Result<NativeFrame?>) -> Unit) {
        @Volatile var cancelled = false
            private set

        private var callback: ((Result<NativeFrame?>) -> Unit)? = callback

        /** Answers null now; the read ends on its own. */
        fun cancel() {
            cancelled = true
            finish(Result.success(null))
        }

        /** Answers once, on the main thread; later answers are dropped. */
        fun finish(result: Result<NativeFrame?>) {
            val answer = callback
            callback = null
            answer?.invoke(result)
        }
    }

    // What the thread keeps open between frames.
    private class Open(
        val retriever: MediaMetadataRetriever,
        val extractor: MediaExtractorCompat,
        val sources: List<MediaDataSource>,
        val longSide: Int,
    )

    private val main = Handler(Looper.getMainLooper())
    private val thread: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "mpx-frames").apply { isDaemon = true }
    }
    private val readers = OpenReaders(source.readerApi)

    // On the main thread.
    private var job: Job? = null
    private var closed = false

    // The job on the thread, which the sources ask whether to go on.
    @Volatile private var running: Job? = null

    // On the thread.
    private var open: Open? = null

    fun read(request: NativeFrameRequest, callback: (Result<NativeFrame?>) -> Unit) {
        if (closed) return callback(Result.success(null))
        // The Dart side asks for one at a time; a caller that does not is told.
        if (job != null) return callback(Result.failure(unreadable("a frame is being read")))
        val next = Job(callback)
        job = next
        thread.execute { perform(request, next) }
    }

    /** Ends the frame being read, which answers null. */
    fun cancel() {
        val ending = job ?: return
        job = null
        ending.cancel()
        wake(ending)
    }

    fun close() {
        if (closed) return
        closed = true
        cancel()
        thread.execute { release() }
        thread.shutdown()
    }

    // A native cancel wakes only the reads blocked at that moment, so a
    // running one is woken again until it ends.
    private fun wake(ending: Job) {
        if (running !== ending) return
        readers.cancelAll()
        main.postDelayed({ wake(ending) }, REWAKE_MS)
    }

    private fun perform(request: NativeFrameRequest, job: Job) {
        if (job.cancelled) return
        running = job
        val result =
            try {
                Result.success<NativeFrame?>(extract(request, open ?: open().also { open = it }))
            } catch (error: Throwable) {
                // A source the platform cannot read, or reads woken by a
                // cancel, whose answer went out already.
                release()
                Result.failure(error as? FlutterError ?: unreadable("$error"))
            } finally {
                running = null
            }
        // Reads a cancel cut short may have left the platform with less of the
        // file than there is, without an error.
        if (job.cancelled) release()
        main.post {
            if (this.job === job) this.job = null
            job.finish(result)
        }
    }

    // --- On the thread -------------------------------------------------------

    private fun open(): Open {
        val sources = ArrayList<MediaDataSource>()
        val retriever = MediaMetadataRetriever()
        val extractor = MediaExtractorCompat(context)
        try {
            val file = source.fileUrl
            if (file != null) {
                val uri = Uri.parse(file)
                retriever.setDataSource(context, uri)
                // Not the call with a context: of a gallery's video it closes the
                // file at once and reads it after that.
                extractor.setDataSource(uri, 0)
            } else {
                retriever.setDataSource(cached(sources))
                extractor.setDataSource(cached(sources))
            }
            val track =
                (0 until extractor.trackCount).firstOrNull {
                    val mime = extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    mime != null && mime.startsWith("video/")
                } ?: throw unreadable("it has no picture")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val longSide =
                max(format.getInteger(MediaFormat.KEY_WIDTH), format.getInteger(MediaFormat.KEY_HEIGHT))
            return Open(retriever, extractor, sources, longSide)
        } catch (error: Throwable) {
            letGo(retriever, extractor, sources)
            throw error
        }
    }

    private fun cached(sources: MutableList<MediaDataSource>): MediaDataSource =
        HbcMediaDataSource(source.readerApi, source.cacheKey, readers) {
                running?.cancelled ?: false
            }
            .also { sources.add(it) }

    private fun release() {
        val held = open ?: return
        open = null
        letGo(held.retriever, held.extractor, held.sources)
    }

    private fun letGo(
        retriever: MediaMetadataRetriever,
        extractor: MediaExtractorCompat,
        sources: List<MediaDataSource>,
    ) {
        extractor.release()
        retriever.release()
        // Closed by then, or never handed over; closing twice does nothing.
        sources.forEach { it.close() }
    }

    private fun extract(request: NativeFrameRequest, open: Open): NativeFrame {
        val position = max(0, request.positionUs)
        val key = if (request.exact) null else keyFrameNear(open.extractor, position)
        val time = key ?: shownAt(open.extractor, position) ?: throw unreadable("it has no frames")
        val side = request.maxSide?.toInt()?.let { max(1, it) }
        val option =
            if (key != null) MediaMetadataRetriever.OPTION_CLOSEST_SYNC
            else MediaMetadataRetriever.OPTION_CLOSEST
        val frame = picture(open, time, option, side) ?: throw unreadable("no frame at $time us")
        val fitted = if (side == null) frame else FrameBitmaps.fitted(frame, side, side)
        val (width, height) = fitted.width.toLong() to fitted.height.toLong()
        return NativeFrame(time, width, height, FrameBitmaps.rgba(fitted))
    }

    // The key frame nearest to [position], or null when it is further than a
    // strip can stand: a video of few key frames would fill it with one
    // picture.
    private fun keyFrameNear(extractor: MediaExtractorCompat, position: Long): Long? {
        extractor.seekTo(position, MediaExtractorCompat.SEEK_TO_CLOSEST_SYNC)
        val time = extractor.sampleTime
        return time.takeIf { it >= 0 && abs(it - position) <= NEARBY_US }
    }

    private fun shownAt(extractor: MediaExtractorCompat, position: Long): Long? {
        extractor.seekTo(position, MediaExtractorCompat.SEEK_TO_PREVIOUS_SYNC)
        return SampleTimes.shownAt(position, { extractor.sampleTime }, { extractor.advance() })
    }

    // The retriever scales while it decodes where it can, but also up: it is
    // asked to only for a side below the picture's own.
    private fun picture(open: Open, time: Long, option: Int, side: Int?): Bitmap? =
        if (side != null && side < open.longSide &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1
        ) {
            open.retriever.getScaledFrameAtTime(time, option, side, side)
        } else {
            open.retriever.getFrameAtTime(time, option)
        }

    companion object {
        fun unreadable(message: String) = FlutterError("unreadable", message)

        // How far a frame that need not be exact may be from its time.
        private const val NEARBY_US = 1_000_000L

        // How often a cancelled request's reads are woken until it ends.
        private const val REWAKE_MS = 1_000L
    }
}
