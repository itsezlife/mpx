package dev.mpx.capture

import dev.mpx.core.LayerProgram
import java.io.File
import kotlin.math.ceil
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

// The table is Flutter's: mpx_core's test/edit/layer_test.dart keeps it equal
// to what a canvas is given, and draws the program with its numbers.
class VideoLayerPlaceTest {
    @Test
    fun liesWhereTheEditorShowedIt() {
        val rows = File("../../mpx_core/test/edit/layer_cases.csv").readLines().drop(1)
        assertTrue(rows.size >= 8)
        for (row in rows) {
            val cells = row.split(",")
            fun number(at: Int) = cells[at].toDouble()
            fun whole(at: Int) = cells[at].toInt()
            val map = VideoFrameMap(
                whole(1),
                whole(2),
                VideoEdit.Geometry(
                    centerX = number(3),
                    centerY = number(4),
                    width = number(5),
                    height = number(6),
                    angle = number(7),
                    quarterTurns = whole(8),
                    mirrored = cells[9].toBooleanStrict(),
                ),
                whole(10),
                whole(11),
            )
            val moving = VideoEdit.Moving(
                path = "/loop.mpxf",
                centerX = number(12),
                centerY = number(13),
                width = number(14),
                height = number(15),
                angle = number(16),
                mirrored = cells[17].toBooleanStrict(),
            )
            val place = VideoLayerPlace.of(moving, map, whole(18), whole(19))
            val name = cells[0]
            assertEquals(name, number(20), place.width.toDouble(), 0.01)
            assertEquals(name, number(21), place.height.toDouble(), 0.01)
            for (i in 0 until 4) {
                assertEquals("$name: step $i", number(22 + i), place.step[i].toDouble(), 1e-3)
            }
            for (i in 0 until 16) {
                assertEquals("$name: corner $i", number(26 + i), place.corners[i].toDouble(), 1e-3)
            }
            assertEquals(name, number(42), ceil(place.reduction - 0.01), 0.0)
        }
    }

    @Test
    fun anImageOverAllOfItFillsTheOutput() {
        val full = VideoEdit.Geometry.full(640, 360)
        val place: LayerProgram.Place =
            VideoLayerPlace.whole(VideoFrameMap(640, 360, full, 320, 180), 1280, 720)
        assertEquals(320f, place.width, 0.001f)
        assertEquals(180f, place.height, 0.001f)
        assertEquals(4f, place.reduction, 0.001f)
    }
}
