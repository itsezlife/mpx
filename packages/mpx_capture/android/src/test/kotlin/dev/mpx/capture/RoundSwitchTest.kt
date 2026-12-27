package dev.mpx.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RoundSwitchTest {
    private val ms = 1_000_000L

    private fun switch(expected: Int = 400, look: RoundChangeLook = RoundChangeLook()) =
        RoundSwitch(look, side = 480, expectedWaitMs = expected, startNs = 0)

    @Test
    fun theOldPictureBlursWhileTheOtherCameraOpens() {
        val it = switch()
        // 480 / 48 * 4 * 1.15 = 46, along 1 - (1 - t)^4; then slower and slower.
        for ((at, blur) in listOf(0 to 0f, 100 to 31.445f, 200 to 43.125f, 400 to 46f, 800 to 51.279f)) {
            val frame = it.at(at * ms)
            assertEquals("$at ms", blur, frame.oldBlur, .02f)
            assertEquals(0f, frame.mix, 0f)
            assertFalse(frame.isOver)
        }
        assertEquals(33, it.nextInMs(100 * ms))
    }

    @Test
    fun theNewPictureComesOverItBlurredAndClearsUp() {
        val it = switch()
        assertEquals(500, it.see(500 * ms))
        val blur = it.at(500 * ms).oldBlur
        // 300 ms: 135 mixed, 165 clearing up.
        for ((at, mix, newBlur) in listOf(
            Triple(0f, 0f, 1f), Triple(67.5f, .5f, 1f), Triple(135f, 1f, 1f),
            Triple(217.5f, 1f, .5f), Triple(300f, 1f, 0f),
        )) {
            val frame = it.at(500 * ms + (at * ms).toLong())
            assertEquals("$at ms", mix, frame.mix, .001f)
            assertEquals("$at ms", newBlur, frame.newBlur, .001f)
            assertEquals(blur, frame.oldBlur, 0f)
            assertEquals(at >= 300, frame.isOver)
        }
        // A later frame of it changes nothing.
        assertEquals(500, it.see(520 * ms))
        assertEquals(70, it.nextInMs(510 * ms))
        assertEquals(10, it.nextInMs(790 * ms))
    }

    @Test
    fun aLongWaitHasAShortReveal() {
        for ((expected, reveal) in listOf(200 to 300, 400 to 300, 680 to 258, 2000 to 210)) {
            val it = switch(expected).apply { see(0) }
            assertFalse("$expected", it.at((reveal - 2) * ms).isOver)
            assertTrue("$expected", it.at((reveal + 1) * ms).isOver)
        }
    }

    @Test
    fun aLookOfOneCrossFade() {
        val look = RoundChangeLook(blur = 0f, shortestRevealMs = 200, longestRevealMs = 200, mixShare = 1f)
        val it = switch(look = look)
        assertEquals(0f, it.at(400 * ms).oldBlur, 0f)
        it.see(400 * ms)
        assertEquals(.5f, it.at(500 * ms).mix, .001f)
        assertTrue(it.at(600 * ms).isOver)
        assertEquals(0f, it.at(600 * ms).newBlur, 0f)
    }

    @Test
    fun theNextChangeIsPacedByTheLast() {
        val kept = mutableMapOf<String, String>()
        val times = RoundSwitchTimes(kept::get) { key, value -> kept[key] = value }
        assertEquals(680, times.expectedMs("front"))
        assertEquals(630, times.expectedMs("back"))
        times.add("back", 300)
        times.add("back", 500)
        assertEquals(400, times.expectedMs("back"))
        assertEquals(680, times.expectedMs("front"))
        repeat(8) { times.add("back", 50) }
        assertEquals("the last eight, none under 200", 200, times.expectedMs("back"))
        times.add("front", 9000)
        assertEquals(2000, times.expectedMs("front"))
    }

    @Test
    fun theFilesTimeOnlyGoesForward() {
        val line = RoundTimeline()
        line.start(1000 * ms)
        assertEquals(null, line.place(990 * ms, 0))
        assertEquals(0L, line.place(1000 * ms, 0))
        assertEquals(33 * ms, line.place(1033 * ms, 0))
        // Another camera's frame is older than the last one drawn.
        assertEquals(34 * ms, line.place(1020 * ms, 0))
        line.watch()
        assertEquals(133 * ms, line.place(1133 * ms, 0))
        assertEquals(99 * ms, line.longestGapNs)
        assertEquals("a pause of a second is cut out", 166 * ms, line.place(2166 * ms, 1000 * ms))
    }
}
