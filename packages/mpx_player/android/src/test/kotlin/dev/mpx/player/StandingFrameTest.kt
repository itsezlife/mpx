package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StandingFrameTest {
    private val frame = StandingFrame()

    @Test
    fun standsOnceNoFrameFollows() {
        assertFalse(frame.settle(moves = false))
        assertNull(frame.atUs)

        assertFalse(frame.shown(0, moves = false))
        assertTrue(frame.settle(moves = false))
        assertEquals(0L, frame.atUs)
        assertFalse(frame.settle(moves = false))
    }

    @Test
    fun aPlayStandsUntilItsFirstFrame() {
        stand(at = 100)
        assertFalse(frame.settle(moves = true))
        assertEquals(100L, frame.atUs)

        assertTrue(frame.shown(133, moves = true))
        assertNull(frame.atUs)
        assertFalse(frame.shown(166, moves = true))
    }

    @Test
    fun aFrameThatComesAfterThePauseIsNotTheLastYet() {
        frame.shown(100, moves = true)
        assertFalse(frame.shown(133, moves = false))
        assertNull(frame.atUs)
        assertTrue(frame.settle(moves = false))
        assertEquals(133L, frame.atUs)
    }

    @Test
    fun aSeekWhilePausedGoesFromFrameToFrame() {
        stand(at = 100)
        assertTrue(frame.shown(900, moves = false))
        assertEquals(900L, frame.atUs)
        // The same frame drawn again.
        assertFalse(frame.shown(900, moves = false))
    }

    @Test
    fun isDrawnAgainWhereItStands() {
        assertNull(frame.redrawUs)
        stand(at = 100)
        assertEquals(100L, frame.redrawUs)
    }

    @Test
    fun aSeekIsWhereItIsDrawnAgainUntilItsFrameIsThere() {
        stand(at = 100)
        frame.sought(900)
        // The picture is the old one still, and covered by it.
        assertEquals(100L, frame.atUs)
        assertEquals(900L, frame.redrawUs)

        // One of before the seek, told late.
        frame.shown(133, moves = false, isThere = false)
        assertEquals(900L, frame.redrawUs)

        frame.shown(900, moves = false)
        assertEquals(900L, frame.redrawUs)
        frame.shown(933, moves = true)
        frame.shown(966, moves = false)
        frame.settle(moves = false)
        assertEquals(966L, frame.redrawUs)
    }

    @Test
    fun aPlayFromTheEndIsDrawnAgainFromTheStart() {
        stand(at = 3000)
        frame.sought(0)
        assertEquals(0L, frame.redrawUs)
        assertEquals(3000L, frame.atUs)
    }

    @Test
    fun timesAreFoundByTheChainsOwn() {
        val times = FrameTimes(capacity = 3)
        times.enter(chainUs = 0, mediaUs = 1000)
        times.enter(chainUs = 33, mediaUs = 1033)
        assertEquals(1000L, times.mediaUsOf(0))
        assertEquals(1033L, times.mediaUsOf(33))
        assertNull(times.mediaUsOf(66))

        // The next pass of a loop, then more than are ever on their way.
        times.enter(chainUs = 0, mediaUs = 5)
        times.enter(chainUs = 66, mediaUs = 1066)
        times.enter(chainUs = 99, mediaUs = 1099)
        assertEquals(5L, times.mediaUsOf(0))
        assertNull(times.mediaUsOf(33))
    }

    private fun stand(at: Long) {
        frame.shown(at, moves = false)
        frame.settle(moves = false)
    }
}
