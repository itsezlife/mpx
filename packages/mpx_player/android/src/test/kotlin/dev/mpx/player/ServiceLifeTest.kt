package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Test

class ServiceLifeTest {
    private val did = mutableListOf<String>()
    private var mayStart = true
    private var waiting: Pair<Long, Runnable>? = null
    private val life =
        ServiceLife(
            start = { mayStart.also { did += if (it) "start" else "refused" } },
            leave = { did += "leave" },
            later = { ms, task -> waiting = ms to task },
            cancel = { waiting = null },
        ).apply { staysForMs = 1000 }

    private fun up() {
        life.tell(isAwake = true, isShown = true)
        life.started()
        did.clear()
    }

    @Test
    fun `starts once for what keeps the app awake`() {
        life.tell(isAwake = false, isShown = true)
        assertEquals(emptyList<String>(), did)
        life.tell(isAwake = true, isShown = true)
        life.tell(isAwake = true, isShown = true)
        life.started()
        life.tell(isAwake = true, isShown = false)
        assertEquals(listOf("start"), did)
    }

    @Test
    fun `stays a while after a pause, and then goes`() {
        up()
        life.tell(isAwake = false, isShown = true)
        assertEquals(1000L, waiting?.first)
        assertEquals(emptyList<String>(), did)
        waiting!!.second.run()
        assertEquals(listOf("leave"), did)
    }

    @Test
    fun `is not kept longer by what changes while it stays`() {
        up()
        life.tell(isAwake = false, isShown = true)
        val first = waiting
        life.tell(isAwake = false, isShown = true)
        assertEquals(first, waiting)
    }

    @Test
    fun `goes on when it is played on in time`() {
        up()
        life.tell(isAwake = false, isShown = true)
        life.tell(isAwake = true, isShown = true)
        assertEquals(null, waiting)
        assertEquals(emptyList<String>(), did)
    }

    @Test
    fun `goes at once with the entry`() {
        up()
        life.tell(isAwake = false, isShown = true)
        life.tell(isAwake = false, isShown = false)
        assertEquals(null, waiting)
        assertEquals(listOf("leave"), did)
    }

    @Test
    fun `goes at the pause when it is not to stay`() {
        up()
        life.staysForMs = 0
        life.tell(isAwake = false, isShown = true)
        assertEquals(listOf("leave"), did)
    }

    // The system ends an app whose service is stopped before it came to the
    // foreground.
    @Test
    fun `is not left before it has started`() {
        life.tell(isAwake = true, isShown = true)
        life.tell(isAwake = false, isShown = false)
        assertEquals(listOf("start"), did)
        life.started()
        assertEquals(listOf("start", "leave"), did)
    }

    @Test
    fun `starts again after it went, and tries again after a refusal`() {
        mayStart = false
        life.tell(isAwake = true, isShown = true)
        mayStart = true
        life.tell(isAwake = true, isShown = true)
        life.started()
        life.gone()
        life.tell(isAwake = true, isShown = true)
        assertEquals(listOf("refused", "start", "start"), did)
    }

    // A media button may start it with nothing to play.
    @Test
    fun `started by the system with nothing to do, it goes`() {
        life.started()
        assertEquals(listOf("leave"), did)
    }
}
