package dev.mpx.player

import android.os.SystemClock
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink

/**
 * A player's audio output that any thread can pause at once.
 *
 * ExoPlayer takes its commands on the main thread, which may be busy as a
 * system event comes; the output lives on the playback thread, which is not.
 * Its clock is the player's, so the picture stands with the sound. It stays
 * paused, whatever the player asks, until [unsilence].
 *
 * A volume goes its way on the playback thread for the same reason. [nowMs] is
 * the clock of that way.
 */
@UnstableApi
internal class SilencedAudioSink(
    sink: AudioSink,
    private val nowMs: () -> Long = SystemClock::elapsedRealtime,
) : ForwardingAudioSink(sink) {
    /**
     * Runs a task on the playback thread, that many milliseconds from now;
     * there once the player is.
     */
    @Volatile var onPlayback: ((Runnable, Long) -> Unit)? = null

    // All three on the playback thread.
    private val ramp = VolumeRamp(1f)
    private var share = 1f
    private var way = 0

    @Volatile private var isSilenced = false

    /** Pauses it. On any thread; it does not wait. */
    fun silence() {
        isSilenced = true
        onPlayback?.invoke(Runnable { if (isSilenced) super.pause() }, 0)
    }

    /** The host speaks again: the player's next start is one. */
    fun unsilence() {
        isSilenced = false
    }

    override fun play() {
        if (!isSilenced) super.play()
    }

    /** Goes evenly to [volume] over [overMs]. On any thread. */
    fun goToVolume(volume: Float, overMs: Long) {
        onPlayback?.invoke(
            Runnable {
                ramp.goTo(volume, overMs, nowMs())
                way += 1
                step(way)
            },
            0,
        )
    }

    private fun step(ofWay: Int) {
        if (ofWay != way) return
        val now = nowMs()
        super.setVolume(share * ramp.at(now))
        if (!ramp.isOver(now)) onPlayback?.invoke(Runnable { step(ofWay) }, STEP_MS)
    }

    /** The player's own volume, of which [goToVolume] takes a share. */
    override fun setVolume(volume: Float) {
        share = volume
        super.setVolume(volume * ramp.at(nowMs()))
    }

    private companion object {
        // Finer than a level's step can be heard.
        const val STEP_MS = 10L
    }
}
