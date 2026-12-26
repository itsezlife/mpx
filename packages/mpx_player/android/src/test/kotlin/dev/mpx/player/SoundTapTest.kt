package dev.mpx.player

import androidx.media3.common.C
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Test

class SoundTapTest {
    private var now = 1000L
    private val told = ArrayList<List<Int>>()
    private val tap = SoundTap(nowMs = { now }) { bytes ->
        val samples = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        told += List(samples.remaining()) { samples.get(it).toInt() }
    }

    private fun play(vararg samples: Int) {
        val buffer = ByteBuffer.allocateDirect(samples.size * 2).order(ByteOrder.nativeOrder())
        for (sample in samples) buffer.putShort(sample.toShort())
        buffer.flip()
        tap.handleBuffer(buffer)
    }

    @Test
    fun `tells the last samples, no oftener than asked`() {
        tap.flush(48_000, 1, C.ENCODING_PCM_16BIT)
        play(1, 2, 3)
        assertEquals(emptyList<List<Int>>(), told)
        tap.listen(samples = 3, everyMs = 64)
        play(1, 2)
        assertEquals(listOf(listOf(1, 2)), told)
        now += 63
        play(3, 4)
        assertEquals(1, told.size)
        now += 1
        play(5)
        assertEquals(listOf(3, 4, 5), told.last())
        tap.stop()
        now += 64
        play(6)
        assertEquals(2, told.size)
    }

    @Test
    fun `both channels in one`() {
        tap.flush(48_000, 2, C.ENCODING_PCM_16BIT)
        tap.listen(samples = 4, everyMs = 64)
        play(100, 200, -32_768, -32_768)
        assertEquals(listOf(listOf(150, -32_768)), told)
    }

    @Test
    fun `nothing of before a seek, and nothing of another encoding`() {
        tap.flush(48_000, 1, C.ENCODING_PCM_16BIT)
        tap.listen(samples = 4, everyMs = 0)
        play(1, 2)
        tap.flush(48_000, 1, C.ENCODING_PCM_16BIT)
        play(3)
        assertEquals(listOf(3), told.last())
        tap.flush(48_000, 1, C.ENCODING_PCM_FLOAT)
        play(4)
        assertEquals(2, told.size)
    }
}
