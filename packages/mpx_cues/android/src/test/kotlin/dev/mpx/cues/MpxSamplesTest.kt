package dev.mpx.cues

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/** A queue of a time of its own. */
private class FakeQueue : MpxCueQueue {
    private val work = ArrayList<Pair<Long, () -> Unit>>()
    var now = 0L

    override fun post(work: () -> Unit) = after(0, work)

    override fun after(milliseconds: Long, work: () -> Unit) {
        this.work += now + milliseconds to work
    }

    fun pass(milliseconds: Long = 0) {
        val until = now + milliseconds
        while (true) {
            val next = work.filter { it.first <= until }.minByOrNull { it.first } ?: break
            work.remove(next)
            now = next.first
            next.second()
        }
        now = until
    }
}

/**
 * The platform as the samples see it. A file is three numbers: what it is
 * (0 cannot be read, 1 can by the pool, 2 only by a player), how many tens of
 * milliseconds it sounds, and how many thousands of bytes it is decoded.
 */
private class FakeSystem(private val queue: FakeQueue) : MpxSampleSystem {
    val calls = ArrayList<String>()
    val players = ArrayList<FakePlayer>()
    var starts = true
    var loadsIn = 0L
    private var last = 0

    override fun read(file: ByteArray): MpxSampleFacts? =
        if (file[0] == 0.toByte()) null else MpxSampleFacts(file[1] * 10L, file[2] * 1000L)

    override fun pool(usage: Int, streams: Int): MpxSamplePool {
        calls += "pool $usage of $streams"
        return object : MpxSamplePool {
            override fun load(file: ByteArray, loaded: (Int?) -> Unit) {
                val sound = if (file[0] == 1.toByte()) ++last else null
                calls += "load $sound"
                queue.after(loadsIn) { loaded(sound) }
            }

            override fun unload(sound: Int) = call("unload $sound")

            override fun play(sound: Int, volume: Float): Int? {
                if (!starts) return null
                last += 1
                calls += "stream $last of $sound at $volume"
                return last
            }

            override fun silence(stream: Int) = call("silence $stream")

            override fun stop(stream: Int) = call("stop $stream")

            override fun release() = call("release pool $usage")
        }
    }

    override fun player(file: ByteArray, usage: Int): MpxSamplePlayer? =
        if (file[0] == 0.toByte()) null else FakePlayer(this, usage).also { players += it }

    fun call(name: String) {
        calls += name
    }

    fun take(): List<String> = calls.toList().also { calls.clear() }
}

private class FakePlayer(private val system: FakeSystem, val usage: Int) : MpxSamplePlayer {
    override var onOver: ((Boolean) -> Unit)? = null
    val calls = ArrayList<String>()

    override fun play(volume: Float): Boolean {
        calls += "play $volume"
        return system.starts
    }

    override fun silence() {
        calls += "silence"
    }

    override fun rest() {
        calls += "rest"
    }

    override fun release() {
        calls += "release"
    }
}

class MpxSamplesTest {
    private val queue = FakeQueue()
    private val system = FakeSystem(queue)
    private val samples = MpxSamples(system, queue)
    private val setup =
        MpxSampleSetup(pooledAs = INTERFACE, preparedAs = NOTICE, streams = 3, largestPooled = 50_000)
    private val ended = HashMap<Int, Boolean>()

    /** A tenth of a second, 10 KB decoded. */
    private val tick = byteArrayOf(1, 10, 10)

    /** A second, 100 KB decoded: too long for the pool of these tests. */
    private val tone = byteArrayOf(1, 100, 100)

    private fun open(file: ByteArray, setup: MpxSampleSetup = this.setup): Int? {
        var answer: Int? = -1
        samples.open(file, setup) { answer = it }
        queue.pass()
        assertEquals("answered", false, answer == -1)
        return answer
    }

    private fun play(sample: Int, voice: Int, usage: Int = INTERFACE, volume: Float = 1f) {
        samples.play(sample, voice, volume, usage) {
            assertNull("ended twice", ended.put(voice, it))
        }
        queue.pass()
    }

    @Test
    fun aShortSampleIsHeldByThePoolAndEndsWhenItsTimeIsOver() {
        val sample = open(tick)!!
        assertEquals(listOf("pool 13 of 3", "load 1"), system.take())
        play(sample, voice = 7, volume = .5f)
        assertEquals(listOf("stream 2 of 1 at 0.5"), system.take())
        queue.pass(99)
        assertEquals(emptyMap<Int, Boolean>(), ended)
        queue.pass(1)
        assertEquals(mapOf(7 to true), ended)
        assertEquals("the end of the sound is not cut", emptyList<String>(), system.take())
        assertEquals(0, system.players.size)
    }

    @Test
    fun twoPlaysOfOneSampleSixtyMillisecondsApartAreTwo() {
        val sample = open(tick)!!
        system.take()
        play(sample, voice = 1)
        queue.pass(60)
        play(sample, voice = 2)
        assertEquals(2, system.take().size)
        queue.pass(40)
        assertEquals(mapOf(1 to true), ended)
        queue.pass(60)
        assertEquals(mapOf(1 to true, 2 to true), ended)
    }

    @Test
    fun samplesOfOneSetupShareAPoolAndAnotherSetupHasItsOwn() {
        open(tick)
        open(tick)
        open(tick, setup.copy(streams = 9))
        assertEquals(
            listOf("pool 13 of 3", "pool 13 of 9"),
            system.take().filter { it.startsWith("pool") },
        )
    }

    @Test
    fun onePlayMoreThanThePoolHasStreamsEndsTheOldest() {
        val sample = open(tick)!!
        for (voice in 1..3) play(sample, voice)
        system.take()
        play(sample, voice = 4)
        assertEquals(listOf("stop 2", "stream 5 of 1 at 1.0"), system.take())
        assertEquals(mapOf(1 to true), ended)
    }

    @Test
    fun aSampleTooLongForThePoolWaitsOnAPlayerAndIsUsedAgain() {
        val sample = open(tone)!!
        assertEquals("no pool for it", emptyList<String>(), system.take())
        assertEquals(listOf(NOTICE), system.players.map { it.usage })
        play(sample, voice = 1, usage = NOTICE, volume = .5f)
        assertEquals(1, system.players.size)
        assertEquals("play 0.5", system.players[0].calls.last())
        queue.pass(5000)
        assertEquals("its player tells its end", emptyMap<Int, Boolean>(), ended)
        system.players[0].onOver!!(true)
        queue.pass()
        assertEquals(mapOf(1 to true), ended)
        play(sample, voice = 2, usage = NOTICE)
        assertEquals(1, system.players.size)
    }

    @Test
    fun aFileThePoolCannotDecodeIsPlayedByAPlayer() {
        val sample = open(byteArrayOf(2, 10, 10))
        assertNotNull(sample)
        assertEquals(1, system.players.size)
    }

    @Test
    fun anotherUsageHasAPlayerOfItsOwn() {
        val sample = open(tick)!!
        system.take()
        play(sample, voice = 1, usage = ALARM)
        play(sample, voice = 2, usage = ALARM)
        assertEquals(emptyList<String>(), system.take())
        assertEquals(listOf(ALARM, ALARM), system.players.map { it.usage })
        system.players.forEach { it.onOver!!(true) }
        queue.pass()
        // One is kept for the next play, one is enough.
        assertEquals(1, system.players.count { it.calls.last() == "release" })
        play(sample, voice = 3, usage = ALARM)
        assertEquals(2, system.players.size)
        play(sample, voice = 4, usage = NOTICE)
        assertEquals(3, system.players.size)
    }

    @Test
    fun aPlayerThatBrokeEndsItsVoiceAndIsNotUsedAgain() {
        val sample = open(tone)!!
        play(sample, voice = 1, usage = NOTICE)
        system.players[0].onOver!!(false)
        queue.pass()
        assertEquals(mapOf(1 to true), ended)
        assertEquals("release", system.players[0].calls.last())
        play(sample, voice = 2, usage = NOTICE)
        assertEquals(2, system.players.size)
    }

    @Test
    fun aFileItCannotReadIsNotOpen() {
        assertNull(open(byteArrayOf(0, 10, 10)))
        play(1, voice = 1)
        assertEquals(mapOf(1 to false), ended)
    }

    @Test
    fun whatDoesNotStartIsNoSound() {
        val short = open(tick)!!
        val long = open(tone)!!
        system.starts = false
        play(short, voice = 1)
        play(long, voice = 2, usage = NOTICE)
        queue.pass(5000)
        assertEquals(mapOf(1 to false, 2 to false), ended)
        assertEquals("release", system.players[0].calls.last())
    }

    @Test
    fun aStoppedVoiceFallsSilentFirstAndEndsOnce() {
        val sample = open(tick)!!
        play(sample, voice = 1)
        play(sample, voice = 2, usage = ALARM)
        system.take()
        for (voice in 1..2) repeat(2) { samples.stop(voice) }
        queue.pass()
        assertEquals("silence 2", system.take().first())
        assertEquals("silence", system.players[0].calls.last())
        assertEquals(emptyMap<Int, Boolean>(), ended)
        queue.pass(500)
        assertEquals(mapOf(1 to true, 2 to true), ended)
        assertEquals(listOf("stop 2"), system.take().filter { it.startsWith("stop") })
        assertEquals("rest", system.players[0].calls.last())
        samples.stop(1)
        queue.pass()
        assertEquals(emptyList<String>(), system.take())
    }

    @Test
    fun aClosedSampleIsNotPlayedAndWhatSoundsGoesOn() {
        val sample = open(tick)!!
        play(sample, voice = 1)
        play(sample, voice = 2, usage = ALARM)
        system.take()
        samples.close(sample)
        play(sample, voice = 3)
        assertEquals(mapOf(3 to false), ended)
        assertEquals("the pool still plays it", emptyList<String>(), system.take())
        queue.pass(100)
        assertEquals(listOf("unload 1"), system.take())
        system.players[0].onOver!!(true)
        queue.pass()
        assertEquals("release", system.players[0].calls.last())
        val other = open(tone)!!
        samples.close(other)
        queue.pass()
        assertEquals("a player that waits goes with it", listOf("release"), system.players[1].calls)
    }

    @Test
    fun nothingSoundsOnceTheEngineIsGone() {
        val sample = open(tick)!!
        val long = open(tone)!!
        play(sample, voice = 1)
        play(long, voice = 2, usage = NOTICE)
        system.take()
        system.loadsIn = 10
        var late: Int? = -1
        samples.open(tick, setup) { late = it }
        queue.pass()
        samples.detach()
        queue.pass()
        assertEquals(mapOf(1 to true, 2 to true), ended)
        assertEquals("release pool 13", system.take().last())
        assertEquals("release", system.players[0].calls.last())
        queue.pass(10)
        assertNull(late)
        assertNull(open(tick))
        play(sample, voice = 3)
        assertEquals(false, ended[3])
    }

    private companion object {
        const val INTERFACE = 13
        const val NOTICE = 5
        const val ALARM = 4
    }
}
