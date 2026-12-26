package dev.mpx.player

import androidx.media3.exoplayer.audio.AudioSink
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Test

class SilencedAudioSinkTest {
    private val calls = ArrayList<String>()
    private val real =
        Proxy.newProxyInstance(javaClass.classLoader, arrayOf(AudioSink::class.java)) { _, method, _ ->
            calls += method.name
            null
        } as AudioSink
    private val posted = ArrayList<Runnable>()
    private val sink = SilencedAudioSink(real).also { sink -> sink.onPlayback = { posted += it } }

    private fun run() = posted.toList().also { posted.clear() }.forEach(Runnable::run)

    @Test
    fun itPausesOnThePlaybackThread() {
        sink.play()
        sink.silence()
        assertEquals(listOf("play"), calls)
        run()
        assertEquals(listOf("play", "pause"), calls)
    }

    @Test
    fun nothingStartsItUntilTheHostSaysSo() {
        sink.play()
        sink.silence()
        run()
        // The player, not told yet, starts again after a stall.
        sink.play()
        assertEquals(listOf("play", "pause"), calls)
        sink.release()
        sink.unsilence()
        sink.play()
        assertEquals(listOf("play", "pause", "release", "play"), calls)
    }

    @Test
    fun aHostFasterThanThePlaybackThreadWins() {
        sink.play()
        sink.silence()
        sink.unsilence()
        run()
        assertEquals(listOf("play"), calls)
    }

    @Test
    fun withoutAPlaybackThreadItOnlyStaysSilent() {
        val early = SilencedAudioSink(real)
        early.silence()
        early.play()
        assertEquals(emptyList<String>(), calls)
    }
}
