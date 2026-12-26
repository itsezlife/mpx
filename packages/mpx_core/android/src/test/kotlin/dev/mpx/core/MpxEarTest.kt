package dev.mpx.core

import org.junit.Assert.assertEquals
import org.junit.Test

private class FakeEarSystem : MpxEarSystem {
    private val calls = ArrayList<String>()

    override fun readDistance(reads: Boolean) {
        calls += "distance $reads"
    }

    override fun readMotion(every: Int?) {
        calls += "motion $every"
    }

    override fun darken(darkens: Boolean) {
        calls += "dark $darkens"
    }

    fun take(): List<String> = calls.toList().also { calls.clear() }
}

class MpxEarTest {
    private val system = FakeEarSystem()
    private val ear = MpxEar(system)
    private val raised = MpxEarSense(near = true, motionEvery = 30_000, turnsScreenOff = true)

    @Test
    fun `calls the platform for what changes only`() {
        ear.sense(MpxEarSense())
        assertEquals(emptyList<String>(), system.take())
        ear.sense(raised.copy(turnsScreenOff = false))
        assertEquals(listOf("distance true", "motion 30000"), system.take())
        ear.sense(raised)
        ear.sense(raised)
        assertEquals(listOf("dark true"), system.take())
        ear.sense(raised.copy(motionEvery = null))
        assertEquals(listOf("motion null"), system.take())
    }

    @Test
    fun `P-40 gives the screen back before the sensors`() {
        ear.sense(raised)
        system.take()
        ear.sense(MpxEarSense())
        assertEquals(listOf("dark false", "distance false", "motion null"), system.take())
    }

    @Test
    fun `P-40 closed it keeps nothing and takes nothing`() {
        ear.sense(raised)
        system.take()
        ear.close()
        ear.close()
        assertEquals(listOf("dark false", "distance false", "motion null"), system.take())
        ear.sense(raised)
        assertEquals(emptyList<String>(), system.take())
    }
}
