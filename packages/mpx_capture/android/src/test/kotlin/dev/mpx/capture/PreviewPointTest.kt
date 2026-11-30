package dev.mpx.capture

import org.junit.Assert.assertEquals
import org.junit.Test

// A tap on the preview focuses on the frame's point under it, whichever way
// the interface has turned the preview.
class PreviewPointTest {
    @Test
    fun undoesTheTurnAndTheMirror() {
        // The shown top left corner, by turn and mirror -> the frame's point.
        val table = listOf(
            Triple(0, false, 0.0 to 0.0),
            Triple(1, false, 0.0 to 1.0),
            Triple(2, false, 1.0 to 1.0),
            Triple(3, false, 1.0 to 0.0),
            Triple(-1, false, 1.0 to 0.0),
            Triple(0, true, 1.0 to 0.0),
            Triple(1, true, 0.0 to 0.0),
            Triple(2, true, 0.0 to 1.0),
            Triple(3, true, 1.0 to 1.0),
        )
        for ((turns, mirrored, frame) in table) {
            assertEquals("$turns $mirrored", frame, PreviewPoint.toFrame(0.0, 0.0, turns, mirrored))
        }
        // Off the corners: a point a quarter in and a tenth down, turned
        // once, lies a tenth in and three quarters down the frame.
        assertEquals(0.1 to 0.75, PreviewPoint.toFrame(0.25, 0.1, 1, false))
    }
}
