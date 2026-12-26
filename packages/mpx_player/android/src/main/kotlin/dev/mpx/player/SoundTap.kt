package dev.mpx.player

import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.TeeAudioProcessor
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Tells of the last samples of a player's sound, now and then: before its
 * volume and its speed, all channels in one. The sound passes here a little
 * before it is heard, by what the output holds ready.
 *
 * It copies the sound on its way inside the player, so it needs no permission.
 * [listen] and [stop] on any thread; [tell] is called on the playback thread.
 */
@UnstableApi
internal class SoundTap(
    private val nowMs: () -> Long = SystemClock::elapsedRealtime,
    private val tell: (samples: ByteArray, delayMs: Long) -> Unit,
) : TeeAudioProcessor.AudioBufferSink {
    private class Wish(val samples: Int, val everyMs: Long) {
        val last = ShortArray(samples)
        var count = 0L

        /** Samples since the last window, and when that one was told. */
        var passed = 0L
        var toldAt = Long.MIN_VALUE / 2
    }

    @Volatile private var wish: Wish? = null
    private var channels = 0
    private var rate = 0

    fun listen(samples: Int, everyMs: Long) {
        wish = Wish(samples, everyMs)
    }

    fun stop() {
        wish = null
    }

    override fun flush(sampleRateHz: Int, channelCount: Int, encoding: Int) {
        channels = if (encoding == C.ENCODING_PCM_16BIT) channelCount else 0
        rate = sampleRateHz
        // What was before a seek is not told after it.
        wish?.run {
            count = 0
            passed = 0
        }
    }

    override fun handleBuffer(buffer: ByteBuffer) {
        val wish = wish ?: return
        val channels = channels
        if (channels == 0) return
        val every = maxOf(1, rate * wish.everyMs / 1000)
        while (buffer.remaining() >= channels * 2) {
            var sum = 0
            repeat(channels) { sum += buffer.getShort() }
            wish.last[(wish.count++ % wish.samples).toInt()] = (sum / channels).toShort()
            if (++wish.passed >= every) {
                wish.passed = 0
                tellInTurn(wish)
            }
        }
    }

    // The output takes the sound a few hundred milliseconds at once.
    private fun tellInTurn(wish: Wish) {
        val now = nowMs()
        val at = maxOf(now, wish.toldAt + wish.everyMs)
        if (at - now > MOST_AHEAD_MS) return
        wish.toldAt = at
        tell(wish.bytes(), at - now)
    }

    private fun Wish.bytes(): ByteArray {
        val size = minOf(count, samples.toLong()).toInt()
        val bytes = ByteBuffer.allocate(size * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (at in count - size until count) bytes.putShort(last[(at % samples).toInt()])
        return bytes.array()
    }

    companion object {
        /** How late a window may be told; one that would be later is left out. */
        const val MOST_AHEAD_MS = 300L
    }
}
