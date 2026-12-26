package dev.mpx.player

import androidx.media3.common.C
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Test

/** A sound of 1000 samples a second, so that one is a millisecond. */
class SoundTapTest {
    private var now = 1000L
    private val told = ArrayList<Pair<Long, List<Int>>>()
    private val tap = SoundTap(nowMs = { now }) { bytes, delayMs ->
        val samples = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        told += (now + delayMs) to List(samples.remaining()) { samples.get(it).toInt() }
    }

    private fun flush(channels: Int = 1, encoding: Int = C.ENCODING_PCM_16BIT) = tap.flush(1000, channels, encoding)

    private fun play(samples: Iterable<Int>) {
        val list = samples.toList()
        val buffer = ByteBuffer.allocateDirect(list.size * 2).order(ByteOrder.nativeOrder())
        for (sample in list) buffer.putShort(sample.toShort())
        buffer.flip()
        tap.handleBuffer(buffer)
    }

    @Test
    fun `tells the last samples each time that much has passed`() {
        flush()
        play(1..9)
        assertEquals(0, told.size)
        tap.listen(samples = 3, everyMs = 4)
        play(1..3)
        assertEquals(0, told.size)
        play(4..5)
        assertEquals(listOf(1000L to listOf(2, 3, 4)), told)
        tap.stop()
        play(6..20)
        assertEquals(1, told.size)
    }

    @Test
    fun `what comes at once is told evenly`() {
        flush()
        tap.listen(samples = 2, everyMs = 10)
        play(1..40)
        assertEquals(listOf(1000L, 1010L, 1020L, 1030L), told.map { it.first })
        assertEquals(listOf(listOf(9, 10), listOf(19, 20), listOf(29, 30), listOf(39, 40)), told.map { it.second })
        now += 40
        play(41..50)
        assertEquals(1040L, told.last().first)
        // After a pause it does not catch up.
        now += 5000
        play(51..70)
        assertEquals(listOf(6040L, 6050L), told.takeLast(2).map { it.first })
    }

    @Test
    fun `a sound that passes faster than it is told leaves some out`() {
        flush()
        tap.listen(samples = 2, everyMs = 10)
        play(1..2000)
        assertEquals(1000L + SoundTap.MOST_AHEAD_MS, told.last().first)
    }

    @Test
    fun `both channels in one`() {
        flush(channels = 2)
        tap.listen(samples = 4, everyMs = 2)
        play(listOf(100, 200, -32_768, -32_768))
        assertEquals(listOf(150, -32_768), told.single().second)
    }

    @Test
    fun `nothing of before a seek, and nothing of another encoding`() {
        flush()
        tap.listen(samples = 4, everyMs = 2)
        play(1..2)
        flush()
        play(3..4)
        assertEquals(listOf(3, 4), told.last().second)
        flush(encoding = C.ENCODING_PCM_FLOAT)
        play(5..8)
        assertEquals(2, told.size)
    }
}
