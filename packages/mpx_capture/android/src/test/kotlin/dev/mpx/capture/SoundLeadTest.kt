package dev.mpx.capture

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class SoundLeadTest {
    // 1 ms is 8 frames of 2 channels at 8 kHz; a frame is 4 bytes.
    private val format = AudioFormat(8000, 2, C.ENCODING_PCM_16BIT)

    private fun ready(us: Long) = SoundLead(us).apply {
        assertEquals(format, configure(format))
        flush()
    }

    private fun SoundLead.pass(bytes: ByteArray): ByteArray {
        val input = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        input.put(bytes).flip()
        queueInput(input)
        assertEquals("the input is taken whole", 0, input.remaining())
        val output = getOutput()
        return ByteArray(output.remaining()).also(output::get)
    }

    @Test
    fun dropsTheLeadAcrossBuffersAndKeepsTheRest() {
        val lead = ready(us = 1000)
        val sound = ByteArray(48) { it.toByte() }
        assertArrayEquals(ByteArray(0), lead.pass(sound.copyOfRange(0, 20)))
        assertArrayEquals(sound.copyOfRange(32, 40), lead.pass(sound.copyOfRange(20, 40)))
        assertArrayEquals(sound.copyOfRange(40, 48), lead.pass(sound.copyOfRange(40, 48)))
    }

    // A cut inside a frame would swap the channels.
    @Test
    fun cutsOnWholeFrames() {
        val sound = ByteArray(16) { it.toByte() }
        assertArrayEquals(sound.copyOfRange(4, 16), ready(us = 249).pass(sound))
    }
}
