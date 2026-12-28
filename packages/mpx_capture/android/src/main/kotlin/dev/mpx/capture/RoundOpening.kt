package dev.mpx.capture

/**
 * From which frame on a camera that opens counts. Many sensors give black
 * frames first; shown they would be a flash, and in the file they would be its
 * first picture and a flash at every loop.
 *
 * Waits [longestMs] at most from the first frame on: what is black after that,
 * a covered lens, is the picture.
 */
internal class RoundOpening(private val longestMs: Long) {
    private var isOpen = longestMs <= 0
    private var firstNs = -1L

    /** How long its black frames were left out. */
    var waitedMs = 0
        private set

    /** Whether the frame of [nowNs] counts; [isBlack] looks at it. */
    fun takes(nowNs: Long, isBlack: () -> Boolean): Boolean {
        if (isOpen) return true
        if (firstNs < 0) firstNs = nowNs
        val ageMs = (nowNs - firstNs) / 1_000_000
        if (ageMs < longestMs && isBlack()) return false
        isOpen = true
        waitedMs = ageMs.toInt()
        return true
    }

    companion object {
        /** What a channel of a black picture has at most: the sensor's noise. */
        private const val BLACK = 16

        /** Whether nothing in the RGBA [pixels] is brighter than black. */
        fun isBlack(pixels: ByteArray): Boolean =
            pixels.indices.all { it % 4 == 3 || (pixels[it].toInt() and 0xFF) <= BLACK }
    }
}
