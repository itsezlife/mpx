package dev.mpx.capture

import androidx.annotation.OptIn
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer

/**
 * Drops the first [us] microseconds of the sound: a trim that starts between
 * two frames is read from the frame before, sound included.
 */
@OptIn(UnstableApi::class)
internal class SoundLead(private val us: Long) : BaseAudioProcessor() {
    private var left = 0L

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat = inputAudioFormat

    @Deprecated("Media3's own replacement calls this one.")
    override fun onFlush() {
        left = us * inputAudioFormat.sampleRate / 1_000_000 * inputAudioFormat.bytesPerFrame
    }

    override fun queueInput(input: ByteBuffer) {
        val dropped = minOf(left, input.remaining().toLong()).toInt()
        left -= dropped
        input.position(input.position() + dropped)
        if (input.hasRemaining()) replaceOutputBuffer(input.remaining()).put(input).flip()
    }
}
