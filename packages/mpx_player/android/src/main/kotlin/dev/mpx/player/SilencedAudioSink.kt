package dev.mpx.player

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
 */
@UnstableApi
internal class SilencedAudioSink(sink: AudioSink) : ForwardingAudioSink(sink) {
    /** Runs a task on the playback thread; there once the player is. */
    @Volatile var onPlayback: ((Runnable) -> Unit)? = null

    @Volatile private var isSilenced = false

    /** Pauses it. On any thread; it does not wait. */
    fun silence() {
        isSilenced = true
        onPlayback?.invoke(Runnable { if (isSilenced) super.pause() })
    }

    /** The host speaks again: the player's next start is one. */
    fun unsilence() {
        isSilenced = false
    }

    override fun play() {
        if (!isSilenced) super.play()
    }
}
