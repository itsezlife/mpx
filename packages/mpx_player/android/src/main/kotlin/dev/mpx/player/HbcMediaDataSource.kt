package dev.mpx.player

import android.media.MediaDataSource
import java.io.IOException

/**
 * A platform data source (the metadata retriever's, the media extractor's)
 * over one published ranged resource: reads go to the cached sparse file and
 * block, on the reading thread, only while bytes are missing. Once
 * [cancelled] holds, every read fails at once: a native cancel wakes only the
 * reads blocked at that moment.
 */
internal class HbcMediaDataSource(
    private val api: Long,
    private val key: String,
    private val readers: OpenReaders,
    private val cancelled: () -> Boolean,
) : MediaDataSource() {
    private val reader: Long = HbcNative.open(api, key)

    init {
        if (reader == 0L) throw IOException("$key is not published to the native reader")
        readers.add(reader)
    }

    private var closed = false

    override fun getSize(): Long {
        if (cancelled()) throw IOException("read of $key cancelled")
        val length = HbcNative.length(api, reader, true)
        return if (length < 0) -1 else length
    }

    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (size == 0) return 0
        if (cancelled()) throw IOException("read of $key cancelled")
        val read = HbcNative.read(api, reader, position, buffer, offset, size)
        if (read == 0L) return -1
        if (read < 0) throw IOException("read of $key failed ($read)")
        return read.toInt()
    }

    // The platform may close it from a thread of its own.
    @Synchronized
    override fun close() {
        if (closed) return
        closed = true
        readers.close(reader)
    }
}
