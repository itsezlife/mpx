package dev.mpx.player

import androidx.media3.exoplayer.audio.AudioSink
import java.lang.reflect.Proxy
import org.junit.Assert.assertEquals
import org.junit.Test

class SilencedAudioSinkTest {
    private val calls = ArrayList<String>()
    private val real =
        Proxy.newProxyInstance(javaClass.classLoader, arrayOf(AudioSink::class.java)) { _, method, arguments ->
            calls += method.name
            if (method.name == "setVolume") volumes += arguments[0] as Float
            null
        } as AudioSink
    private val volumes = ArrayList<Float>()
    private var now = 0L
    private val posted = ArrayList<Runnable>()
    private val sink = SilencedAudioSink(real) { now }.also { sink ->
        sink.onPlayback = { task, _ -> posted += task }
    }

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
    fun aVolumeGoesItsWayOnThePlaybackThreadAlone() {
        sink.setVolume(1f)
        sink.goToVolume(0f, overMs = 100)
        assertEquals(listOf(1f), volumes)
        run()
        now = 50
        run()
        now = 100
        run()
        run()
        assertEquals(listOf(1f, 1f, 0.5f, 0f), volumes)
        assertEquals(emptyList<Runnable>(), posted)
    }

    @Test
    fun aLaterVolumeEndsTheWayOfTheOneBefore() {
        sink.goToVolume(0f, overMs = 100)
        run()
        now = 50
        sink.goToVolume(1f, overMs = 0)
        run()
        run()
        assertEquals(listOf(1f, 0.5f, 1f), volumes)
    }

    @Test
    fun thePlayersOwnVolumeIsAShareOfIt() {
        sink.goToVolume(0.5f, overMs = 0)
        run()
        sink.setVolume(0.5f)
        assertEquals(listOf(0.5f, 0.25f), volumes)
    }

    @Test
    fun withoutAPlaybackThreadItOnlyStaysSilent() {
        val early = SilencedAudioSink(real)
        early.silence()
        early.play()
        assertEquals(emptyList<String>(), calls)
    }
}
