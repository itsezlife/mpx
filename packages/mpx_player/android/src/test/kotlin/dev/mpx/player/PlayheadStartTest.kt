package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PlayheadStartTest {
    private val start = PlayheadStart()

    // When a player at [fromMs] is told to move that says it plays from 0 and
    // whose sound starts at [soundMs]: its position is of the last turn of its
    // loop, every 10 ms, and the time since.
    private fun toldAt(fromMs: Long, soundMs: Long, speed: Float = 1f): Long {
        for (now in 0L..3000L step PlayheadStart.CHECK_MS) {
            val turn = now - now % 10
            val played = maxOf(0L, turn - soundMs)
            val position = fromMs + ((played + now % 10) * speed).toLong()
            if (start.moves(isPlaying = true, position, speed, now)) return now
            assertEquals(fromMs, start.positionMs(position))
        }
        return -1
    }

    @Test
    fun itMovesOnceItsSoundDoes() {
        for (speed in listOf(0.5f, 1f, 2f)) {
            for (soundMs in listOf(0L, 40L, 130L, 400L)) {
                start.moves(isPlaying = false, 0, speed, 0)
                val at = toldAt(fromMs = 33950, soundMs = soundMs, speed = speed)
                assertTrue("$speed x, sound at $soundMs: told at $at", at > soundMs)
                assertTrue("$speed x, sound at $soundMs: told at $at", at <= soundMs + 90)
            }
        }
    }

    @Test
    fun oneThatNeverMovesIsToldInTheEnd() {
        val at = toldAt(fromMs = 0, soundMs = 100_000)
        assertTrue("$at", at in PlayheadStart.LIMIT_MS..PlayheadStart.LIMIT_MS + 16)
    }

    @Test
    fun aPauseOrASeekStartsItAnew() {
        assertTrue(toldAt(fromMs = 1000, soundMs = 50) > 50)
        assertFalse(start.isAwaited)
        assertFalse(start.moves(isPlaying = false, 1100, 1f, 5000))
        assertFalse(start.isAwaited)
        assertFalse(start.moves(isPlaying = true, 9000, 1f, 5010))
        assertTrue(start.isAwaited)
        assertEquals(9000, start.positionMs(9008))
        assertFalse(start.moves(isPlaying = true, 9008, 1f, 5020))
        assertTrue(start.moves(isPlaying = true, 9030, 1f, 5050))
        assertEquals(9030, start.positionMs(9030))
    }

    @Test
    fun aWrapIsAMove() {
        assertFalse(start.moves(isPlaying = true, 19_990, 1f, 0))
        assertTrue(start.moves(isPlaying = true, 5, 1f, 16))
    }
}
