package dev.mpx.core

import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Why a file of moving pictures cannot be drawn: it is not one, or it is damaged. */
class FrameLoopException(message: String, cause: Throwable? = null) :
    IOException("a damaged frame loop: $message", cause)

/**
 * Which frame of a loop shows when: the arithmetic of the Dart `FrameLoop`, in
 * whole numbers.
 */
class FrameLoopTiming(private val periodUs: Long, private val frameRate: Long) {
    val count: Long get() = (periodUs - 1) * frameRate / 1_000_000 + 1

    /**
     * The frame shown [timeUs] after the output began. Half a millisecond
     * more, as a container may round the time of a frame down.
     */
    fun frameAt(timeUs: Long): Int = ((timeUs + 500) % periodUs * frameRate / 1_000_000).toInt()
}

/**
 * The frame loop in a file, read a frame at a time, on one thread. The form of
 * the file is with the Dart `FrameLoop`. Fails with a [FrameLoopException]
 * when it is not one, or is damaged.
 */
class FrameLoopFile(path: String) : Closeable {
    val width: Int
    val height: Int
    val timing: FrameLoopTiming
    private val places: LongArray
    private val file = try {
        RandomAccessFile(File(path), "r")
    } catch (error: IOException) {
        throw FrameLoopException("cannot be opened", error)
    }
    private val pixels: ByteArray
    private var packed = ByteArray(0)

    init {
        try {
            val head = words(FIXED / 4, 0)
            if (head[0] != MARK) throw FrameLoopException("another mark")
            if (head[1] != FORM) throw FrameLoopException("form ${head[1]}")
            if (head[2] !in 1..MAX_SIDE || head[3] !in 1..MAX_SIDE ||
                head[4] !in 1..MAX_FRAME_RATE || head[5] < 1
            ) {
                throw FrameLoopException("its size or timing")
            }
            timing = FrameLoopTiming(periodUs = head[5], frameRate = head[4])
            if (head[6] != timing.count) throw FrameLoopException("its number of frames")
            width = head[2].toInt()
            height = head[3].toInt()
            val first = FIXED + (head[6] + 1) * 4
            if (file.length() <= first) throw FrameLoopException("cut off")
            val count = head[6].toInt()
            places = words(count + 1, FIXED.toLong())
            if (places.first() != first || places.last() != file.length() ||
                (0 until count).any { places[it] >= places[it + 1] }
            ) {
                throw FrameLoopException("its places")
            }
            pixels = ByteArray(width * height * 4)
        } catch (error: Throwable) {
            file.close()
            throw error
        }
    }

    /** The pixels of frame [index], premultiplied RGBA; good until the next call. */
    fun read(index: Int): ByteArray {
        val length = (places[index + 1] - places[index]).toInt()
        if (packed.size < length) packed = ByteArray(length)
        take(packed, length, places[index])
        val unpacked = Lz4Block.unpack(packed, length, pixels)
        if (unpacked != pixels.size) {
            throw FrameLoopException("frame $index does not unpack to ${pixels.size} bytes")
        }
        return pixels
    }

    override fun close() = file.close()

    private fun words(count: Int, place: Long): LongArray {
        val bytes = ByteArray(count * 4)
        take(bytes, bytes.size, place)
        val words = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        return LongArray(count) { words.getInt(it * 4).toLong() and 0xFFFFFFFFL }
    }

    private fun take(into: ByteArray, length: Int, place: Long) = try {
        file.seek(place)
        file.readFully(into, 0, length)
    } catch (error: IOException) {
        throw FrameLoopException("cut off", error)
    }

    private companion object {
        const val MARK = 0x4658504DL // MPXF
        const val FORM = 1L
        const val FIXED = 32

        // What every GPU takes; past it the head is not to be believed.
        const val MAX_SIDE = 8192L
        const val MAX_FRAME_RATE = 1000L
    }
}
