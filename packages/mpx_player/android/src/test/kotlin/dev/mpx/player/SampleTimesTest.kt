package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class SampleTimesTest {
    private fun shownAt(position: Long, vararg times: Long): Long? {
        var index = 0
        return SampleTimes.shownAt(
            position,
            { times.getOrElse(index) { -1L } },
            { ++index < times.size },
        )
    }

    @Test
    fun givesTheFrameThatShowsNotTheNearest() {
        assertEquals(40L, shownAt(79, 0, 40, 80, 120))
        assertEquals(80L, shownAt(80, 0, 40, 80, 120))
    }

    @Test
    fun looksPastReorderedSamples() {
        // Decode order: a frame shown at 80 follows one shown at 160.
        assertEquals(80L, shownAt(90, 0, 160, 80, 40, 120))
    }

    @Test
    fun looksPastTheNextKeyFrame() {
        // 200 is a key frame; 160 leans on it and comes after it.
        assertEquals(160L, shownAt(170, 0, 40, 80, 120, 200, 160))
    }

    @Test
    fun passesOverSamplesBeforeTheEdit() {
        assertEquals(0L, shownAt(10, -80, -40, 0, 40))
        assertEquals(40L, shownAt(10, -80, 40, 80))
        assertNull(shownAt(10, -80, -40))
    }

    @Test
    fun givesTheLastFramePastTheEndAndTheFirstBeforeTheStart() {
        assertEquals(120L, shownAt(900, 0, 40, 80, 120))
        assertEquals(20L, shownAt(0, 20, 100, 60))
        assertNull(shownAt(0))
    }
}
