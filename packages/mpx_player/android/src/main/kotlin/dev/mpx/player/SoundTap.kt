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
    private val tell: (ByteArray) -> Unit,
) : TeeAudioProcessor.AudioBufferSink {
    private class Wish(val samples: Int, val everyMs: Long) {
        val last = ShortArray(samples)
        var count = 0L
        var toldAt: Long? = null
    }

    @Volatile private var wish: Wish? = null
    private var channels = 0

    fun listen(samples: Int, everyMs: Long) {
        wish = Wish(samples, everyMs)
    }

    fun stop() {
        wish = null
    }

    override fun flush(sampleRateHz: Int, channelCount: Int, encoding: Int) {
        channels = if (encoding == C.ENCODING_PCM_16BIT) channelCount else 0
        // What was before a seek is not told after it.
        wish?.count = 0
    }

    override fun handleBuffer(buffer: ByteBuffer) {
        val wish = wish ?: return
        val channels = channels
        if (channels == 0) return
        while (buffer.remaining() >= channels * 2) {
            var sum = 0
            repeat(channels) { sum += buffer.getShort() }
            wish.last[(wish.count++ % wish.samples).toInt()] = (sum / channels).toShort()
        }
        val now = nowMs()
        val toldAt = wish.toldAt
        if (wish.count == 0L || (toldAt != null && now - toldAt < wish.everyMs)) return
        wish.toldAt = now
        tell(wish.bytes())
    }

    private fun Wish.bytes(): ByteArray {
        val size = minOf(count, samples.toLong()).toInt()
        val bytes = ByteBuffer.allocate(size * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (at in count - size until count) bytes.putShort(last[(at % samples).toInt()])
        return bytes.array()
    }
}
