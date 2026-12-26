package dev.mpx.core

import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The platform as the hand sees it: it writes down each call and its thread. */
private class FakeSoundSystem : MpxSoundSystem {
    val calls = CopyOnWriteArrayList<String>()
    val threads = CopyOnWriteArrayList<Thread>()
    var refuses = false
    var onRequest: () -> Unit = {}
    @Volatile var headset = false

    private fun call(name: String) {
        calls += name
        threads += Thread.currentThread()
    }

    override fun open(hand: MpxSoundHand) = call("open")

    override fun requestFocus(setup: MpxSoundSetup): Boolean {
        call("request ${setup.focus}")
        onRequest()
        return !refuses
    }

    override fun abandonFocus() = call("abandon")

    override fun talkThrough(devices: List<String>, deviceId: String?) =
        call("through $devices $deviceId")

    override fun hearNoisy(hears: Boolean) = call("noisy $hears")

    override fun watchNear(watches: Boolean) = call("near $watches")

    override fun hasHeadset(): Boolean {
        threads += Thread.currentThread()
        return headset
    }

    override fun close() = call("close")

    fun take(): List<String> = calls.toList().also { calls.clear() }
}

class MpxSoundHandTest {
    private val queue = Executors.newSingleThreadExecutor()
    private val system = FakeSoundSystem()
    private val heard = CopyOnWriteArrayList<MpxSoundSignal>()
    private val hand = MpxSoundHand(system, queue) { heard += it }
    private val outputs = ArrayList<Long>()

    private val music = MpxSoundSetup(focus = "gain", content = "music")
    private val beside = MpxSoundSetup(focus = "none", content = "movie")

    @After
    fun tearDown() {
        outputs.forEach(MpxSoundOutputs::remove)
        queue.shutdownNow()
    }

    private fun settle() = queue.submit {}.get(5, TimeUnit.SECONDS)

    private fun apply(setup: MpxSoundSetup?, near: Boolean = false): Boolean {
        var given: Boolean? = null
        hand.apply(setup, near) { given = it }
        settle()
        return given!!
    }

    private fun output(told: (MpxSoundAttributes) -> Unit = {}, pause: () -> Unit): Long =
        MpxSoundOutputs.add(pause, told).also { outputs += it }

    @Test
    fun asksOnceForWhatStandsAndNeverOnTheCallersThread() {
        assertTrue(apply(music))
        assertTrue(apply(music))
        assertEquals(1, system.calls.count { it == "request gain" })
        assertTrue(apply(null))
        assertEquals(1, system.calls.count { it == "abandon" })
        assertFalse(system.threads.contains(Thread.currentThread()))
    }

    @Test
    fun oneRequestServesWhateverSounds() {
        apply(music)
        system.take()
        apply(MpxSoundSetup(focus = "gainTransientMayDuck"))
        val calls = system.take()
        assertTrue(calls.contains("request gainTransientMayDuck"))
        assertFalse(calls.contains("abandon"))
    }

    @Test
    fun besideOtherAppsAsksForNothingAndGivesBackWhatWasAsked() {
        assertTrue(apply(beside))
        assertFalse(system.take().any { it.startsWith("request") || it == "abandon" })
        apply(music)
        system.take()
        assertTrue(apply(beside))
        assertTrue(system.take().contains("abandon"))
    }

    @Test
    fun aRefusalIsAnAnswerAndTheNextMayBeGiven() {
        system.refuses = true
        assertFalse(apply(music))
        system.refuses = false
        assertTrue(apply(music))
        assertEquals(2, system.calls.count { it == "request gain" })
    }

    @Test
    fun aRestAfterARefusalGivesBackWhatStoodBefore() {
        apply(music)
        system.refuses = true
        assertFalse(apply(MpxSoundSetup(focus = "gainTransient")))
        system.take()
        apply(null)
        assertTrue(system.take().contains("abandon"))
    }

    @Test
    fun aPlatformThatThrowsRefuses() {
        system.onRequest = { throw SecurityException("no") }
        assertFalse(apply(music))
    }

    @Test
    fun aHeadsetPulledIsToldWhileSomethingSoundsWithOrWithoutFocus() {
        apply(beside)
        assertTrue(system.take().contains("noisy true"))
        hand.becameNoisy()
        assertEquals(listOf(MpxSoundSignal.Began("outputGone", emptyList())), heard.toList())
        apply(null)
        assertTrue(system.take().contains("noisy false"))
    }

    @Test
    fun aShortLossIsToldWithItsEndAndIsNotAskedForAgain() {
        apply(music)
        system.take()
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        hand.focusChanged(MpxFocusChange.GAINED)
        hand.focusChanged(MpxFocusChange.GAINED)
        assertEquals(
            listOf(
                MpxSoundSignal.Began("lostBriefly", emptyList()),
                MpxSoundSignal.Ended("lostBriefly"),
            ),
            heard.toList(),
        )
        apply(music)
        assertFalse(system.take().contains("request gain"))
    }

    @Test
    fun whoSoundsDuringALossAsksAgainAndTheLossIsOver() {
        apply(music)
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        heard.clear()
        system.take()
        assertTrue(apply(music))
        assertTrue(system.take().contains("request gain"))
        // Taken again, it is told again.
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        assertEquals(listOf(MpxSoundSignal.Began("lostBriefly", emptyList())), heard.toList())
    }

    @Test
    fun aLossWhileTheSoundIsBeingGivenStands() {
        system.onRequest = { hand.focusChanged(MpxFocusChange.LOST_BRIEFLY) }
        apply(music)
        system.onRequest = {}
        system.take()
        hand.focusChanged(MpxFocusChange.GAINED)
        assertEquals(MpxSoundSignal.Ended("lostBriefly"), heard.last())
    }

    @Test
    fun aLossForGoodIsToldBeforeTheEndOfTheShortOne() {
        apply(music)
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        hand.focusChanged(MpxFocusChange.LOST)
        assertEquals(
            listOf(
                MpxSoundSignal.Began("lostBriefly", emptyList()),
                MpxSoundSignal.Began("lostForGood", emptyList()),
                MpxSoundSignal.Ended("lostBriefly"),
            ),
            heard.toList(),
        )
        system.take()
        apply(music)
        assertTrue(system.take().contains("request gain"))
    }

    @Test
    fun aRequestToBeQuieterLastsUntilTheSoundIsBack() {
        apply(music)
        system.take()
        hand.focusChanged(MpxFocusChange.DUCK)
        apply(music)
        assertFalse(system.take().contains("request gain"))
        hand.focusChanged(MpxFocusChange.GAINED)
        assertEquals(
            listOf(
                MpxSoundSignal.Began("duckRequest", emptyList()),
                MpxSoundSignal.Ended("duckRequest"),
            ),
            heard.toList(),
        )
    }

    @Test
    fun whatIsArmedPausesBeforeItIsToldThoughTheQueueIsBusy() {
        val paused = CopyOnWriteArrayList<String>()
        val first = output { paused += "first, told: ${heard.size}" }
        output { paused += "second" }
        apply(music)
        hand.arm(mapOf("outputGone" to listOf(first, 9999L)))
        val busy = CountDownLatch(1)
        queue.execute { busy.await() }
        hand.becameNoisy()
        assertEquals(listOf("first, told: 0"), paused.toList())
        assertEquals(listOf(MpxSoundSignal.Began("outputGone", listOf(first))), heard.toList())
        busy.countDown()
        hand.focusChanged(MpxFocusChange.LOST_BRIEFLY)
        hand.arm(emptyMap())
        hand.becameNoisy()
        assertEquals(1, paused.size)
    }

    @Test
    fun outputsHearWhatTheyAreTakenFor() {
        val told = CopyOnWriteArrayList<MpxSoundAttributes>()
        output(told = { told += it }) {}
        val media = MpxSoundAttributes("media", "speech")
        val talk = MpxSoundAttributes("voiceCommunication", "speech")
        // One that comes hears at once what stands.
        assertEquals(1, told.size)
        told.clear()
        apply(MpxSoundSetup(focus = "gain", usage = "voiceCommunication", devices = listOf("earpiece")))
        apply(MpxSoundSetup(focus = "gain", usage = "voiceCommunication", devices = listOf("earpiece")))
        assertEquals(listOf(talk), told.toList())
        assertEquals(1, system.calls.count { it == "through [earpiece] null" })
        apply(MpxSoundSetup(focus = "gain"))
        assertEquals(listOf(talk, media), told.toList())
        assertEquals("through [] null", system.calls.last { it.startsWith("through") })
    }

    @Test
    fun aRestTakesEverythingBack() {
        apply(MpxSoundSetup(focus = "gain", usage = "voiceCommunication", devices = listOf("earpiece")), near = true)
        assertTrue(system.take().contains("near true"))
        hand.near(true)
        hand.near(true)
        assertEquals(listOf<MpxSoundSignal>(MpxSoundSignal.Near(true)), heard.toList())
        apply(null)
        val calls = system.take()
        assertTrue(calls.containsAll(listOf("abandon", "near false", "noisy false", "through [] null")))
        // The sensor off, the phone is at no ear.
        assertEquals(MpxSoundSignal.Near(false), heard.last())
    }

    @Test
    fun aHeadsetIsToldAsItComesAndGoes() {
        system.headset = true
        hand.devicesChanged()
        hand.devicesChanged()
        settle()
        system.headset = false
        hand.devicesChanged()
        settle()
        assertEquals(
            listOf<MpxSoundSignal>(MpxSoundSignal.Headset(true), MpxSoundSignal.Headset(false)),
            heard.toList(),
        )
    }

    @Test
    fun aHeadsetThatComesIsTalkedThroughAtOnce() {
        apply(MpxSoundSetup(focus = "gain", devices = listOf("headset")))
        system.take()
        system.headset = true
        hand.devicesChanged()
        settle()
        assertEquals(listOf("through [headset] null"), system.take())
    }

    @Test
    fun closedItGivesTheSoundBackAndIsSilent() {
        apply(music)
        system.take()
        hand.close()
        hand.close()
        settle()
        val calls = system.take()
        assertEquals(1, calls.count { it == "abandon" })
        assertEquals(1, calls.count { it == "close" })
        hand.focusChanged(MpxFocusChange.LOST)
        hand.becameNoisy()
        hand.near(true)
        assertTrue(heard.isEmpty())
        assertFalse(apply(music))
    }

    @Test
    fun theSensorIsTrustedOnceItToldTwoThings() {
        val stuck = MpxProximity(maximum = 5f)
        assertEquals(null, stuck.read(0f))
        assertEquals(null, stuck.read(0f))
        val sensor = MpxProximity(maximum = 8f)
        assertEquals(null, sensor.read(8f))
        assertEquals(true, sensor.read(1f))
        assertEquals(false, sensor.read(6f))
        assertEquals(true, sensor.read(4.9f))
        assertEquals(false, sensor.read(8f))
        // One that knows only near and far, and calls far something small.
        val coarse = MpxProximity(maximum = 1f)
        assertEquals(null, coarse.read(1f))
        assertEquals(true, coarse.read(0f))
        assertEquals(false, coarse.read(1f))
    }
}
