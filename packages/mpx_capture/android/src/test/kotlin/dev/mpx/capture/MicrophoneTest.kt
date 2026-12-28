package dev.mpx.capture

import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** A microphone a test speaks into. */
private class SpokenSource(private val refusal: CaptureException? = null) : MicrophoneSource {
    /** What the next reads give: samples, or a code below zero. */
    val reads = LinkedBlockingQueue<Any>()
    @Volatile var stops = 0

    override fun start() {
        refusal?.let { throw it }
    }

    override fun read(into: ShortArray): Int = when (val next = reads.take()) {
        is ShortArray -> next.copyInto(into).let { next.size }
        else -> next as Int
    }

    override fun stop() {
        stops++
    }
}

class MicrophoneTest {
    private val log = LinkedBlockingQueue<String>()
    private val source = SpokenSource()

    private fun microphone(source: MicrophoneSource = this.source) = Microphone({ source }) { event ->
        log += when (event) {
            is MicrophoneEvent.Sound -> "sound ${event.samples.toList()}"
            MicrophoneEvent.Lost -> "lost"
        }
    }

    private fun Microphone.open() = open { log += if (it == null) "open" else "refused ${it.code}" }

    private fun next() = log.poll(2, TimeUnit.SECONDS)

    private fun quiet() = assertEquals(null, log.poll(50, TimeUnit.MILLISECONDS))

    @Test
    fun isOpenOnceSomethingIsHeard() {
        val microphone = microphone()
        microphone.open()
        quiet()
        source.reads += shortArrayOf(16384, -32768, 0)
        assertEquals("open", next())
        assertEquals("sound [0.5, -1.0, 0.0]", next())
        microphone.close {}
        source.reads += shortArrayOf()
    }

    @Test
    fun whatIsBeingReadComesBeforeItIsClosed() {
        val microphone = microphone()
        microphone.open()
        source.reads += shortArrayOf(0)
        next()
        next()
        microphone.close { log += "closed, ${source.stops} stops" }
        source.reads += shortArrayOf(16384)
        assertEquals("sound [0.5]", next())
        assertEquals("closed, 1 stops", next())
        microphone.close { log += "closed, ${source.stops} stops" }
        assertEquals("closed, 1 stops", next())
        quiet()
    }

    @Test
    fun aDeviceThatGoesAwayIsToldOnceAndIsFree() {
        for (code in listOf(-6, 0)) {
            val source = SpokenSource()
            val microphone = microphone(source)
            microphone.open()
            source.reads += shortArrayOf(16384)
            assertEquals("open", next())
            assertEquals("sound [0.5]", next())
            source.reads += code
            assertEquals("lost", next())
            assertEquals(1, source.stops)
            microphone.close { log += "closed" }
            assertEquals("closed", next())
            quiet()
        }
    }

    // The system goes on with another microphone, and reads go on too.
    @Test
    fun aDeviceTheSystemReplacedIsLostToo() {
        val microphone = microphone()
        microphone.open()
        source.reads += shortArrayOf(0)
        next()
        next()
        microphone.lose()
        microphone.lose()
        source.reads += shortArrayOf(16384)
        assertEquals("lost", next())
        assertEquals(1, source.stops)
        quiet()
    }

    @Test
    fun oneThatDoesNotStartIsAFailure() {
        val source = SpokenSource(CaptureException.permission("no access"))
        val microphone = microphone(source)
        microphone.open()
        assertEquals("refused permission", next())
        microphone.close { log += "closed" }
        assertEquals("closed", next())
        quiet()
        assertEquals("what it took is given back", 1, source.stops)
    }

    @Test
    fun closedOrLostBeforeItWasHeardItNeverOpened() {
        val microphone = microphone()
        microphone.open()
        microphone.close { log += "closed" }
        source.reads += shortArrayOf(1)
        assertEquals("refused failed", next())
        assertEquals("closed", next())
        val other = SpokenSource()
        microphone(other).open()
        other.reads += -6
        assertEquals("refused failed", next())
        quiet()
    }

    @Test
    fun aClosedOneDoesNotOpen() {
        val microphone = microphone()
        microphone.close { log += "closed" }
        assertEquals("closed", next())
        microphone.open()
        assertEquals("refused failed", next())
        assertEquals(0, source.stops)
    }

    @Test
    fun silenceTakesTheTimeOfSound() {
        var samples = 0
        val heard = CountDownLatch(10)
        val microphone = Microphone({ SilentMicrophone() }) { event ->
            if (event is MicrophoneEvent.Sound && heard.count > 0) {
                samples += event.samples.size
                heard.countDown()
            }
        }
        val from = System.nanoTime()
        microphone.open {}
        assertTrue(heard.await(5, TimeUnit.SECONDS))
        val took = (System.nanoTime() - from) / 1_000_000
        microphone.close {}
        assertEquals(9600, samples)
        assertTrue("$took ms", took >= 190)
    }
}
