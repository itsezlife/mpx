package dev.mpx.capture

import java.io.File
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

// The table is Flutter's: test/transcode/frame_map_cases_test.dart keeps it
// equal to what a canvas draws for the same edits. An export must put every
// point of the source on the same output pixel.
class VideoFrameMapTest {
    private class Row(line: String) {
        private val cells = line.split(",")
        val name = cells[0]
        val sourceWidth = cells[1].toInt()
        val sourceHeight = cells[2].toInt()
        val outputWidth = cells[10].toInt()
        val outputHeight = cells[11].toInt()
        val map = VideoFrameMap(
            sourceWidth,
            sourceHeight,
            VideoEdit.Geometry(
                centerX = cells[3].toDouble(),
                centerY = cells[4].toDouble(),
                width = cells[5].toDouble(),
                height = cells[6].toDouble(),
                angle = cells[7].toDouble(),
                quarterTurns = cells[8].toInt(),
                mirrored = cells[9].toBooleanStrict(),
            ),
            outputWidth,
            outputHeight,
        )
        val points = cells.drop(12).map { it.toDouble() }.chunked(4)

        // Through device coordinates and back, as the GPU does it: y up,
        // -1 to 1, the matrix by columns.
        fun land(x: Double, y: Double): Pair<Double, Double> {
            val u = x / sourceWidth * 2 - 1
            val v = 1 - y / sourceHeight * 2
            val m = map.matrix
            val outU = m[0] * u + m[4] * v + m[12]
            val outV = m[1] * u + m[5] * v + m[13]
            return (outU + 1) / 2 * outputWidth to (1 - outV) / 2 * outputHeight
        }
    }

    private val rows = File("../test/transcode/frame_map_cases.csv").readLines().drop(1).map(::Row)

    @Test
    fun landsWhereTheEditorShowedIt() {
        assertTrue(rows.size >= 10)
        for (row in rows) {
            for ((x, y, toX, toY) in row.points) {
                val (landedX, landedY) = row.land(x, y)
                assertEquals("${row.name}: x of $x, $y", toX, landedX, 0.01)
                assertEquals("${row.name}: y of $x, $y", toY, landedY, 0.01)
            }
        }
    }

    @Test
    fun leavesDepthAndPerspectiveAlone() {
        for (row in rows) {
            val m = row.map.matrix
            assertEquals(16, m.size)
            val untouched = listOf(2, 3, 6, 7, 8, 9, 11, 14).map { m[it] }
            assertTrue(row.name, untouched.all { it == 0f })
            assertEquals(row.name, 1f, m[10])
            assertEquals(row.name, 1f, m[15])
        }
    }

    // Off by the last bit of a sine, a whole frame would lose its edge row.
    @Test
    fun turnsOfAWholeFrameAreExact() {
        for (turns in 0..3) {
            val full = VideoEdit.Geometry.full(1920, 1080).copy(quarterTurns = turns)
            val m = VideoFrameMap(1920, 1080, full, 1920, 1080).matrix
            for (at in listOf(0, 1, 4, 5)) assertTrue(abs(m[at]) == 0f || abs(m[at]) == 1f)
            assertTrue(m[12] == 0f && m[13] == 0f)
        }
    }

    @Test
    fun tellsHowFarItReduces() {
        val whole = VideoEdit.Geometry.full(3840, 2160)
        assertEquals(1.0, VideoFrameMap(3840, 2160, whole, 3840, 2160).reduction, 0.0)
        assertEquals(3.0, VideoFrameMap(3840, 2160, whole, 1280, 720).reduction, 0.0)
        val turned = whole.copy(quarterTurns = 1)
        assertEquals(3.0, VideoFrameMap(3840, 2160, turned, 720, 1280).reduction, 0.0)
    }
}
