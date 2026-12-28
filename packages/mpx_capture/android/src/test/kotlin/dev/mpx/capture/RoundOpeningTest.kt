package dev.mpx.capture

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RoundOpeningTest {
    private fun ms(value: Long) = value * 1_000_000

    /** Which of the frames, by their time and whether they are black, count. */
    private fun RoundOpening.taken(vararg frames: Pair<Long, Boolean>) =
        frames.map { (at, black) -> takes(ms(1000 + at)) { black } }

    @Test
    fun aCameraThatOpensWithAPictureIsTakenAtOnce() {
        val opening = RoundOpening(longestMs = 600)
        assertEquals(listOf(true, true), opening.taken(0L to false, 33L to false))
        assertEquals(0, opening.waitedMs)
    }

    @Test
    fun blackFramesBeforeTheFirstPictureAreLeftOut() {
        val opening = RoundOpening(longestMs = 600)
        assertEquals(
            listOf(false, false, false, true),
            opening.taken(0L to true, 66L to true, 133L to true, 166L to false),
        )
        assertEquals(166, opening.waitedMs)
    }

    @Test
    fun aPictureThatGoesBlackLaterStays() {
        val opening = RoundOpening(longestMs = 600)
        opening.taken(0L to false)
        assertTrue(opening.takes(ms(1033)) { error("nobody looks any more") })
    }

    @Test
    fun aCoveredCameraIsTakenBlackInTheEnd() {
        val opening = RoundOpening(longestMs = 600)
        assertEquals(
            listOf(false, false, true, true),
            opening.taken(0L to true, 599L to true, 600L to true, 633L to true),
        )
        assertEquals(600, opening.waitedMs)
    }

    @Test
    fun withNoTimeToWaitEveryFrameCounts() {
        val opening = RoundOpening(longestMs = 0)
        assertTrue(opening.takes(ms(1)) { error("nobody looks") })
        assertEquals(0, opening.waitedMs)
    }

    @Test
    fun aPictureIsBlackWithNothingBrightInIt() {
        fun rgba(vararg channels: Int) = ByteArray(channels.size) { channels[it].toByte() }
        assertTrue(RoundOpening.isBlack(rgba(0, 0, 0, 255, 5, 4, 3, 255)))
        assertFalse(RoundOpening.isBlack(rgba(0, 0, 0, 255, 0, 40, 0, 255)))
        // Above 127 a byte is negative.
        assertFalse(RoundOpening.isBlack(rgba(0, 0, 0, 255, 200, 200, 200, 255)))
    }
}
