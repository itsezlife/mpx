package dev.mpx.player

import org.junit.Assert.assertEquals
import org.junit.Test

class PictureLayoutTest {
    private fun of(rotation: Int, producerTurns: Boolean, drawnUpright: Boolean) =
        PictureLayout.of(1920, 1080, rotation, producerTurns, drawnUpright)

    @Test
    fun theDecoderDrawsStoredPixelsAndDartTurnsThem() {
        for ((rotation, turns) in listOf(0 to 0, 90 to 1, 180 to 2, 270 to 3, -90 to 3)) {
            assertEquals(
                "$rotation",
                PictureLayout(1920, 1080, 1920, 1080, turns),
                of(rotation, producerTurns = false, drawnUpright = false),
            )
        }
    }

    @Test
    fun aProducerThatTurnsShowsAnUprightPictureOfStoredPixels() {
        for (rotation in listOf(0, 180)) {
            assertEquals(
                PictureLayout(1920, 1080, 1920, 1080, 0),
                of(rotation, producerTurns = true, drawnUpright = false),
            )
        }
        for (rotation in listOf(90, 270)) {
            assertEquals(
                PictureLayout(1920, 1080, 1080, 1920, 0),
                of(rotation, producerTurns = true, drawnUpright = false),
            )
        }
    }

    // Turned twice, a portrait video would lie on its side.
    @Test
    fun aChainDrawsUprightOnAnUprightSurface() {
        for (producerTurns in listOf(false, true)) {
            for (rotation in listOf(0, 180)) {
                assertEquals(
                    PictureLayout(1920, 1080, 1920, 1080, 0),
                    of(rotation, producerTurns, drawnUpright = true),
                )
            }
            for (rotation in listOf(90, 270)) {
                assertEquals(
                    PictureLayout(1080, 1920, 1080, 1920, 0),
                    of(rotation, producerTurns, drawnUpright = true),
                )
            }
        }
    }
}
