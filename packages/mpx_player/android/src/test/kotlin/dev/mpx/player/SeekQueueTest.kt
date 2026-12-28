package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SeekQueueTest {
    private val seeks = SeekQueue()

    // The places whose frame shows, for a finger that asks for a new one every
    // 16 ms over [forMs], with seeks of [seekMs].
    private fun drag(forMs: Long, seekMs: Long): List<Long> {
        seeks.stop()
        val shown = ArrayList<Long>()
        var under: Long? = null
        var since = 0L
        fun start(place: Long, now: Long) {
            seeks.started(now)
            under = place
            since = now
        }
        for (now in 0..forMs) {
            if (now % 16 == 0L && seeks.asks(now)) start(now, now)
            val place = under ?: continue
            val took = now - since
            val isShown = took >= seekMs
            val isChecked = took > 0 && took % SeekQueue.CHECK_MS == 0L
            val isOver = isShown || (isChecked && seeks.isGivenUp(now, 0, hasMedia = true))
            if (!isOver) continue
            if (isShown) shown.add(place)
            under = null
            seeks.ended()?.let { start(it, now) }
        }
        return shown
    }

    @Test
    fun everySeekShowsItsFrameWhileTheFingerMoves() {
        assertTrue(drag(forMs = 6000, seekMs = 5).size > 300)
        for (seekMs in listOf(90L, 150L, 400L, 1000L)) {
            val shown = drag(forMs = 6000, seekMs = seekMs).size
            assertTrue("$seekMs ms: $shown", shown >= 6000 / (seekMs + 16) - 1)
        }
    }

    @Test
    fun missingBytesHoldTheNextUpForAMoment() {
        seeks.started(0)
        assertFalse(seeks.asks(700))
        assertFalse(seeks.isGivenUp(nowMs = 90, waitMs = 90, hasMedia = false))
        assertTrue(seeks.isGivenUp(nowMs = 110, waitMs = 105, hasMedia = false))
        assertEquals(700L, seeks.ended())
    }

    @Test
    fun aWaitForWhatComesLaterIsNoReason() {
        seeks.started(0)
        assertFalse(seeks.isGivenUp(nowMs = 900, waitMs = 900, hasMedia = true))
    }

    @Test
    fun oneThatNeverEndsIsGivenUp() {
        seeks.started(0)
        seeks.asks(5)
        assertFalse(seeks.isGivenUp(SeekQueue.LIMIT_MS - 1, waitMs = 0, hasMedia = true))
        assertTrue(seeks.isGivenUp(SeekQueue.LIMIT_MS, waitMs = 0, hasMedia = true))
        assertEquals(5L, seeks.ended())
    }

    @Test
    fun onlyTheLastPlaceIsKept() {
        assertTrue(seeks.asks(1))
        seeks.started(0)
        assertFalse(seeks.asks(2))
        assertFalse(seeks.asks(3))
        assertEquals(3L, seeks.nextUs)
        assertEquals(3L, seeks.ended())
        assertNull(seeks.nextUs)
        assertNull(seeks.ended())
        assertTrue(seeks.asks(4))
    }
}
