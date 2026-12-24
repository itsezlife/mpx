package dev.mpx.capture

import dev.mpx.core.VideoTone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

// The maps are those the Dart transcode_plan_encoder_test.dart expects.
class VideoEditTest {
    @Test
    fun aPlanWithoutEditsHasNone() {
        assertNull(VideoEdit.from(mapOf("width" to 640, "edited" to false)))
        assertNull(VideoEdit.from(mapOf("width" to 640)))
    }

    // The channel sends a small number as an Int, a large one as a Long.
    @Test
    fun readsACopiedTrim() {
        assertEquals(
            VideoEdit(range = VideoEdit.Range(0, 4_000_000_000), muted = true),
            VideoEdit.from(
                mapOf(
                    "edited" to true,
                    "startUs" to 0,
                    "endUs" to 4_000_000_000L,
                    "muted" to true,
                ),
            ),
        )
    }

    private val drawn = mapOf(
        "edited" to true,
        "overlay" to "/edits/over.png",
        "cropCenterX" to 900.0,
        "cropCenterY" to 500.0,
        "cropWidth" to 800.0,
        "cropHeight" to 600.0,
        "cropAngle" to 12.5,
        "quarterTurns" to 3,
        "mirrored" to true,
        "frameRate" to 30.0,
    )

    @Test
    fun readsADrawnPlan() {
        assertEquals(
            VideoEdit(
                overlay = "/edits/over.png",
                geometry = VideoEdit.Geometry(900.0, 500.0, 800.0, 600.0, 12.5, 3, true),
                frameRate = 30.0,
            ),
            VideoEdit.from(drawn),
        )
    }

    // The channel sends doubles as a DoubleArray and bytes as a ByteArray.
    @Test
    fun readsColourChanges() {
        val numbers = DoubleArray(17) { it / 10.0 }
        val curves = ByteArray(256 * 2 * 4) { it.toByte() }
        val tone = mapOf("edited" to true, "tone" to numbers)
        assertEquals(VideoEdit(tone = VideoTone(numbers)), VideoEdit.from(tone))
        assertEquals(
            VideoEdit(tone = VideoTone(numbers, curves)),
            VideoEdit.from(tone + ("toneCurves" to curves)),
        )
        val malformed = listOf(
            tone + ("tone" to DoubleArray(3)),
            tone + ("tone" to listOf(1.0)),
            tone + ("toneCurves" to ByteArray(4)),
        )
        for (broken in malformed) {
            assertThrows(CaptureException::class.java) { VideoEdit.from(broken) }
        }
    }

    // An export with half an edit would look like the edit was wrong.
    @Test
    fun refusesHalfAnEdit() {
        for (key in listOf("cropCenterY", "cropWidth", "cropHeight", "cropAngle", "quarterTurns")) {
            assertThrows(key, CaptureException::class.java) { VideoEdit.from(drawn - key) }
        }
        assertThrows(CaptureException::class.java) {
            VideoEdit.from(mapOf("edited" to true, "startUs" to 1))
        }
    }
}
