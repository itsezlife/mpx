package dev.mpx.cues

import org.junit.Assert.assertEquals
import org.junit.Test

class MpxRingerTest {
    @Test
    fun theRingerByName() {
        val names = (0..3).map { MpxRinger.of(ringer = it, filter = 1).mode }
        assertEquals(listOf("silent", "vibrate", "normal", "normal"), names)
    }

    @Test
    fun anyFilterOfInterruptionsIsAQuietMode() {
        // 0 is what the system says when it does not know, 1 lets all through.
        val quiet = (0..4).map { MpxRinger.of(ringer = 2, filter = it).isQuiet }
        assertEquals(listOf(false, false, true, true, true), quiet)
    }
}
