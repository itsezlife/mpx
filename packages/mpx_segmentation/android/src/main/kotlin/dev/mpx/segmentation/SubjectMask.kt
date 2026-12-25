package dev.mpx.segmentation

import java.nio.FloatBuffer

/** The model's confidence as the bytes that cross the channel. */
object SubjectMask {
    /** One byte, 0 to 255, for each of the [count] confidences in [confidence], read from its start. */
    fun coverage(confidence: FloatBuffer, count: Int): ByteArray {
        val source = confidence.duplicate()
        source.rewind()
        require(source.remaining() == count) { "a mask of ${source.remaining()}, not $count" }
        return ByteArray(count) { (source.get() * 255f + 0.5f).toInt().coerceIn(0, 255).toByte() }
    }
}
