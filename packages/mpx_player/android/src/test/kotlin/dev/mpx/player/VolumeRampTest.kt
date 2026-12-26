package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VolumeRampTest {
    @Test
    fun itGoesEvenlyAndStandsAtItsAim() {
        val ramp = VolumeRamp(1f)
        ramp.goTo(0f, overMs = 500, nowMs = 1000)
        assertEquals(1f, ramp.at(1000), 0f)
        assertEquals(0.5f, ramp.at(1250), 0.001f)
        assertFalse(ramp.isOver(1499))
        assertTrue(ramp.isOver(1500))
        assertEquals(0f, ramp.at(9000), 0f)
    }

    @Test
    fun aNewAimTakesOverFromTheLevelReached() {
        val ramp = VolumeRamp(1f)
        ramp.goTo(0f, overMs = 100, nowMs = 0)
        ramp.goTo(1f, overMs = 100, nowMs = 50)
        assertEquals(0.5f, ramp.at(50), 0.001f)
        assertEquals(0.75f, ramp.at(100), 0.001f)
    }

    @Test
    fun overNoTimeItIsThereAtOnce() {
        val ramp = VolumeRamp(1f)
        ramp.goTo(0.2f, overMs = 0, nowMs = 7)
        assertTrue(ramp.isOver(7))
        assertEquals(0.2f, ramp.at(7), 0f)
    }
}
