package dev.mpx.player

import android.graphics.Bitmap
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A decoded bitmap on its way to the channel. Each call takes its bitmap over. */
internal object FrameBitmaps {
    /** [frame] scaled down into the box, aspect kept; never up. */
    fun fitted(frame: Bitmap, maxWidth: Int, maxHeight: Int): Bitmap {
        val scale = min(1.0, min(maxWidth.toDouble() / frame.width, maxHeight.toDouble() / frame.height))
        if (scale >= 1.0) return frame
        val width = max(1, (frame.width * scale).roundToInt())
        val height = max(1, (frame.height * scale).roundToInt())
        val scaled = Bitmap.createScaledBitmap(frame, width, height, true)
        if (scaled !== frame) frame.recycle()
        return scaled
    }

    /**
     * The pixels of [frame] as premultiplied RGBA, rows packed: ARGB_8888 is
     * laid out as RGBA bytes in memory.
     */
    fun rgba(frame: Bitmap): ByteArray {
        val rgba =
            if (frame.config == Bitmap.Config.ARGB_8888) frame
            else frame.copy(Bitmap.Config.ARGB_8888, false).also { frame.recycle() }
        try {
            val buffer = ByteBuffer.allocate(rgba.byteCount)
            rgba.copyPixelsToBuffer(buffer)
            return packed(buffer.array(), rgba.width, rgba.height, rgba.rowBytes)
        } finally {
            rgba.recycle()
        }
    }

    // Drops the padding a bitmap's rows may carry.
    private fun packed(bytes: ByteArray, width: Int, height: Int, rowBytes: Int): ByteArray {
        val row = width * 4
        if (rowBytes == row) return bytes
        val out = ByteArray(row * height)
        for (y in 0 until height) System.arraycopy(bytes, y * rowBytes, out, y * row, row)
        return out
    }
}
